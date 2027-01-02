"""No host writes. Simulated host snapshots, policy and controller tests."""
from dataclasses import replace
import copy
import os
from pathlib import Path
import sys
import tempfile
import threading
import unittest
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.network import firewall_service as f
from host.network import network_service as n
from host.core.settings_channel import channel, framed, Frames, serve


class Records(unittest.TestCase):
    def test_two_writes_crossing_one_read(self):
        seen=[]
        stop=threading.Event()
        class Receiver:
            @framed
            def handle(self,packet,stopped):
                seen.append(packet)
                if len(seen)==2:stop.set()
        reader,writer=os.pipe()
        self.addCleanup(os.close,reader)
        self.addCleanup(os.close,writer)
        for byte in (b"a",b"b"):
            os.write(writer,byte*2047+b"\x1e")
        with tempfile.TemporaryDirectory() as root:
            worker=threading.Thread(target=serve,args=(Path(root),reader,stop,Receiver()),daemon=True)
            worker.start()
            worker.join(2)
            if worker.is_alive():
                stop.set()
                os.write(writer,b"quit")
                worker.join(1)
        self.assertEqual(seen,[b"a"*2047,b"b"*2047])

    def test_fifo_boundary_keeps_order_and_last_reply(self):
        seen=[]
        @framed
        def accept(_,record,stopped):
            seen.append(record)
            return record
        frames=Frames()
        one,two,three=b"a"*3000,b"b"*3000,b"close"
        data=b"\x1e".join((one,two,three,b""))
        self.assertEqual(accept(None,frames.feed(data[:4096])),one)
        self.assertEqual(accept(None,frames.feed(data[4096:])),three)
        self.assertEqual(seen,[one,two,three])

    @patch("host.core.settings_channel.audit")
    def test_discard_only_the_invalid_record(self,audit):
        frames=Frames()
        self.assertEqual(frames.feed(b"a"*4094+b"\x1e"),b"a"*4094)
        self.assertEqual(frames.feed(b"x"*4095),b"")
        self.assertEqual(frames.feed(b"ignore\x1egood\x1ebad\n\x1eok\x1e"),b"good\x1eok")
        self.assertEqual(audit.call_count,2)


class Firewall(unittest.TestCase):
    def setUp(self):
        self.rules = tuple(f.ufw.read(f"allow tcp 22 {ip} any {ip} in") for ip in ("0.0.0.0/0", "::/0"))
        self.state = f.Snapshot("active","yes","DROP","yes",self.rules,True,("192.0.2.0/24","fe80::/10"),True)

    def test_reject_invalid(self):
        for bad in (["off","any"],["on"],["close"],["remove","-1"],["remove","999"],
                    ["allow","any","Test","tcp:0"],["allow","local","Test","udp:2:1"],
                    ["allow","any","-","tcp:2"],["allow","192.0.2.0/24","Test","tcp:44"],
                    ["allow","any","Test","udp:22","udp:23"],["allow","any","Test","tcp:1,,2"]):
            with self.subTest(bad=bad),self.assertRaises(ValueError):
                f.arguments(self.state,bad)
        for vals in (dict(complete=False),dict(helper=False),dict(enabled="no"),dict(service="unknown"),
                     dict(service="firewalld"),dict(service="nftables"),dict(incoming="")):
            with self.assertRaises(ValueError):
                f.arguments(replace(self.state,**vals),["allow","any","Test","tcp:22"])

    def test_rules_for_addresses_ranges_and_ports(self):
        ask=lambda *r,state=self.state:f.arguments(state,["rule",*r])
        for good in (("deny","in","203.0.113.0/24","first","Bad","any"),("allow","in","198.51.100.7,2001:db8::/32","last","Lab","tcp:22,8000-8010".replace("-",":"),"udp:53"),
                     ("reject","out","any","first","Mail","tcp:25"),("limit","in","any","last","Login","tcp:22")):
            self.assertEqual(ask(*good),["rule",*good])
        self.assertEqual(ask("allow","in","local","last","Near","any")[3],"192.0.2.0/24,fe80::/10")
        for bad in (("deny","in","203.0.113.7/24","first","Bad","any"),("deny","in","0.0.0.0/0","first","Bad","any"),("deny","in","1.2.3.4;id","first","Bad","any"),
                    ("limit","out","any","last","X","tcp:22"),("limit","in","any","last","X","any"),("drop","in","any","last","X","any"),("deny","in","any","middle","X","any"),
                    ("deny","in","any","last","X","tcp:0"),("deny","in","any","last","X","tcp:1","tcp:2"),("deny","in","any","last","--x;","any")):
            with self.subTest(bad=bad),self.assertRaises(ValueError):ask(*bad)
        with self.assertRaises(ValueError):ask("deny","in","2001:db8::/32","first","Six","any",state=replace(self.state,ipv6="no"))

    def test_policies(self):
        self.assertEqual(f.arguments(self.state,["policy","in","reject"]),["policy","in","reject"])
        for bad in (["policy","in","deny"],["policy","in","x"],["policy","both","deny"]):
            with self.assertRaises(ValueError):f.arguments(self.state,bad)

    def test_network_is_chosen_on_host(self):
        for name,ports in f.ufw.SERVICES:
            self.assertEqual(f.arguments(self.state,["allow","local",name,*ports]),
                             ["allow","192.0.2.0/24,fe80::/10",name,*ports])
        with self.assertRaises(ValueError):
            f.arguments(replace(self.state,networks=()),["allow","local","Test","tcp:22"])

    def test_remove_exact_rules(self):
        self.assertEqual(f.arguments(self.state,["remove","0"]),["remove",*[r.raw for r in self.rules]])
        advanced=f.ufw.read("allow tcp 22 0.0.0.0/0 any 0.0.0.0/0 in_eth0")
        for group in ((advanced,), self.rules+self.rules):
            with self.assertRaises(ValueError):
                f.arguments(replace(self.state,rules=group),["remove","0"])

    def test_preflight_and_replay(self):
        with patch.object(f,"snapshot",return_value=self.state) as read, \
             patch.object(f,"output",return_value=""),patch.object(f,"authorize",return_value="OK") as auth:
            controller=f.Controller()
            controller.handle(b"refresh")
            token=controller.token
            controller.handle((token+"\toff").encode())
            controller.handle((token+"\toff").encode())
            auth.assert_called_once_with(["off"])
            read.return_value=replace(self.state,rules=())
            self.assertIn("Settings changed",controller.handle((controller.token+"\toff").encode()))
            controller.handle((controller.token+"\toff").encode(),lambda: True)
            self.assertEqual(auth.call_count,1)

    def test_authorization_argv_and_pilot(self):
        with patch.object(f,"installed_helper",return_value=True),patch.object(f,"has_admin",return_value=False),patch.object(f.subprocess,"run") as run:
            with patch.dict(os.environ,PACIFIC_TEST="1"):
                f.authorize(["off"])
                run.assert_not_called()
            with patch.dict(os.environ,PACIFIC_TEST="0"):
                run.return_value.returncode=126
                self.assertIn("cancelled",f.authorize(["off"]))
                self.assertEqual(run.call_args.args[0],[f.PKEXEC,"--disable-internal-agent",f.ufw.TOOL,"off"])

    def test_missing_rule_files_and_invalid_records(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(f.ufw,"FOLDER",Path(tmp)):
            file=Path(tmp)/"user.rules"
            file.write_text(f.ufw.MARK+self.rules[0].raw+"\n")
            self.assertEqual(f.saved_rules("no"),(self.rules[:1],True))
            self.assertFalse(f.saved_rules("yes")[1])
            file.write_text(f.ufw.MARK+"invalid\n")
            self.assertFalse(f.saved_rules("no")[1])


class Network(unittest.TestCase):
    def setUp(self):
        self.id="cccccccc-8888-4444-8888-444444444444"
        self.profile=n.profile({"connection":{"id":"Demo","type":n.WIRED},
                                "ipv4":{"method":"auto"},"ipv6":{"method":"auto"}})
        self.state=n.Network(radio="on",services={self.id:self.profile})

    def modify(self,**kwargs):
        values={**self.profile,**kwargs}
        return n.action(self.state,self.state,["save",self.id,*[values[k] for k in n.FIELDS]])

    def test_selective_write(self):
        self.assertEqual(self.modify(auto="no"),["connection","modify","uuid",self.id,"connection.autoconnect","no"])
        self.assertEqual(self.modify(method4="manual",ip4="192.0.2.5",mask="255.255.255.0",router4="192.0.2.1")[4:],
                         ["ipv4.method","manual","ipv4.addresses","192.0.2.5/24","ipv4.gateway","192.0.2.1"])
        args=self.modify(method6="manual",ip6="2001:db8::3",prefix="64",dns6="2001:db8::1",
                         domains="example.org",metric="100",mtu="1440",proxy="https://example.org/proxy.pac")
        self.assertIn("2001:db8::3/64",args)
        self.assertIn("proxy.method",args)
        self.assertIn("ipv4.route-metric",args)

    def test_invalid_fields(self):
        for kw in (dict(method4="manual",ip4="192.0.2.5",mask="255.0.255.0"),dict(mtu="500000"),
                   dict(method4="disabled",method6="disabled"),dict(domains="a,,b"),dict(metric="-3"),
                   dict(proxy="file:///tmp/pac"),dict(proxy="http://user:secret@example.org/"),
                   dict(dns4="::1"),dict(auto="on"),dict(client="arbitrary\ttext"),dict(dns6="1.1.1.1")):
            with self.subTest(kw=kw),self.assertRaises(ValueError):
                self.modify(**kw)

    def test_manual_proxy_script_is_round_tripped_exactly(self):
        values = dict(http="proxy.example.org:8080",https="localhost:443",socks="",exclude="*.internal, localhost")
        args = self.modify(**values)
        script = args[args.index("proxy.pac-script")+1]
        parsed = {}
        n.read_proxy(parsed,{"method":1,"pac-script":script})
        self.assertEqual({key:parsed[key] for key in values},values)
        n.read_proxy(parsed,{"method":1,"pac-script":script+" "})
        self.assertTrue(parsed["proxyLocked"])
        for bad in (dict(http="proxy:80000"),dict(http="http://user@example.org:80"),
                    dict(exclude='test");'),dict(proxy="https://example.org/pac")):
            with self.assertRaises(ValueError):
                self.modify(**{**values,**bad})

    @unittest.skipIf(n.dbus is None,"Optional python-dbus unavailable")
    def test_service_creation_inactive_and_validated(self):
        self.profile["device"]="enp2s0"
        for kind,args in (("bridge",["br0"]),("bond",["bond0"]),("vlan",["vlan1","enp2s0","31"]),
                          (n.WIRED,["enp2s0"])):
            settings=n.create_profile(self.state,kind,["Studio",*args])
            self.assertFalse(settings["connection"]["autoconnect"])
        for kind,args in (("vlan",["vlan0","nobody","12"]),("vlan",["vlan0","enp2s0","4095"]),
                          ("wireguard",["wg0","bad"]),("bridge",["enp2s0"]),("unregistered",["dummy0"])):
            with self.assertRaises(ValueError):
                n.create_profile(self.state,kind,["Studio",*args])

    def test_stale_state_and_replay(self):
        with patch.object(n,"snapshot",return_value=self.state) as read,patch.object(n,"apply",return_value="yes") as apply:
            controller=n.Controller()
            controller.handle(b"refresh")
            packet=f"{controller.token}\tup\t{self.id}".encode()
            controller.handle(packet)
            controller.handle(packet)
            apply.assert_called_once_with(["connection","up","uuid",self.id])
            read.return_value=copy.deepcopy(self.state)
            read.return_value.services[self.id]["auto"]="no"
            controller.handle(f"{controller.token}\tup\t{self.id}".encode())
            self.assertEqual(apply.call_count,1)

    def test_wifi_secret_does_not_enter_report(self):
        ap=dict(name="Example",device="/wifi",security="WPA2",strength=70,bssid="88")
        self.state.nearby["/ap"]=ap
        with patch.object(n,"snapshot",return_value=self.state),patch.object(n,"apply",return_value="OK") as call:
            controller=n.Controller()
            controller.handle(b"refresh")
            secret="test-password"
            response=controller.handle(f"{controller.token}\tjoin\t/ap\t{secret}".encode())
            self.assertNotIn(secret,response)
            call.assert_called_once_with(["join","/ap",ap,secret])
        changed=copy.deepcopy(self.state)
        changed.nearby["/ap"]["security"]="Open"
        with self.assertRaises(ValueError):
            n.action(self.state,changed,["join","/ap",""])

    def test_joining_hidden_networks_and_forgetting(self):
        self.state.adapter="/wifi"
        self.assertEqual(n.action(self.state,self.state,["hidden","Attic","WPA3","long enough"]),
                         ["join","/",dict(name="Attic",security="WPA3",device="/wifi"),"long enough",True])
        for bad in (["Attic","WPA3","short"],["Attic","Open","password"],["Attic","Secured","long enough"],["","Open",""],["é","Open",""]):
            with self.subTest(bad=bad),self.assertRaises(ValueError):
                n.action(self.state,self.state,["hidden",*bad])
        with self.assertRaises(ValueError):
            n.action(self.state,self.state,["forget",self.id])          # a cable isn't a network to forget
        self.profile["kind"]="Wi-Fi"
        self.assertEqual(n.action(self.state,self.state,["forget",self.id]),["connection","delete","uuid",self.id])

    @unittest.skipIf(n.dbus is None,"Optional python-dbus unavailable")
    def test_a_refused_password_leaves_no_known_network(self):
        for state,reason,answer in ((2,0,""),(4,7,"password"),(4,53,"failed")):
            with self.subTest(reason=reason),patch.object(n.Manager,"__init__",return_value=None):
                manager,remote=n.Manager(),MagicMock()
                remote.AddAndActivateConnection.return_value=("/profile","/active")
                with patch.object(manager,"obj",return_value=remote),\
                     patch.object(manager,"properties",side_effect=lambda path,suffix="":{"StateReason":(120,reason)} if suffix==".Device" else {"State":state}):
                    self.assertEqual(manager.join("/ap",dict(name="Example",security="WPA3",device="/wifi"),"test-password"),answer)
                self.assertEqual(remote.Delete.called,bool(answer))

    def test_wpa2_rule_is_read(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertFalse(n.refuses_wpa2(Path(tmp)))
            Path(tmp,"a.conf").write_text("[connection-x]\n# wifi-sec.pmf=3\nwifi-sec.pmf=2\n")
            self.assertFalse(n.refuses_wpa2(Path(tmp)))
            Path(tmp,"b.conf").write_text("[connection-x]\nwifi-sec.pmf=3\n")
            self.assertTrue(n.refuses_wpa2(Path(tmp)))

    def test_samples_only_in_hidden_tests(self):
        with patch.dict(os.environ,PACIFIC_TEST="0",PACIFIC_SAMPLES="1"):
            self.assertIs(type(n.controller()),n.Controller)

    def test_active_wifi_link(self):
        m=object.__new__(n.Manager)
        ap=dict(Ssid=b"Home",RsnFlags=0x400,WpaFlags=0,Flags=1,Strength=29,Frequency=5180,HwAddress="00")
        data={n.ROOT:dict(ActiveConnections=["/connection"],Devices=["/device"],WirelessHardwareEnabled=True,WirelessEnabled=True),
              "/connection":dict(Uuid=self.id,State=2),
              "/device":dict(Interface="wifi0",DeviceType=2,ActiveConnection="/connection"),
              "/near":dict(ap,Strength=96,Frequency=2437),"/active":ap}
        wireless=dict(AccessPoints=["/near"],ActiveAccessPoint="/active",Bitrate=866700)
        m.properties=lambda path,suffix="": wireless if suffix==".Device.Wireless" else data[path]
        with patch.object(m,"obj") as obj,patch.object(n,"hardware",return_value={}):
            obj.return_value.ListConnections.return_value=["/profile"]
            obj.return_value.GetSettings.return_value={"connection":{"id":"Home","uuid":self.id,"type":n.WIRELESS},
                                                      n.WIRELESS:{"ssid":b"Home"},"ipv4":{"method":"auto"},"ipv6":{"method":"auto"}}
            state=m.read()
        values={row[1]:row[2] for row in state.encode("token","") if row[0]=="value"}
        self.assertEqual([values[k] for k in ("activeAP","channel","band","security","linkSpeed")],
                         ["/active",36,"5 GHz","WPA3","866.7 Mb/s"])
        current=copy.deepcopy(state)
        current.links["wifi0"]["linkSpeed"]="144 Mb/s"
        values["auto"]="no"
        self.assertEqual(n.action(state,current,["save",self.id,*[values.get(k,"") for k in n.FIELDS]])[4:],
                         ["connection.autoconnect","no"])

    def test_wifi_channels_and_unknowns(self):
        self.assertEqual(n.wifi_link({"Bitrate":0},None),{})
        for freq,band,channel in [(2412,"2.4",1),(2484,"2.4",14),(5745,"5",149),(5935,"6",2),
                                  (5955,"6",1),(6115,"6",33),(7115,"6",233),(58320,"60",1)]:
            link=n.wifi_link({"ActiveAccessPoint":"/ap"},{"security":"Open","frequency":freq})
            self.assertEqual((link["band"],link["channel"]),(band+" GHz",channel))
        self.assertEqual(n.wifi_link({"ActiveAccessPoint":"/ap"},{"security":"Open","frequency":0}),
                         {"security":"Open","activeAP":"/ap"})

    def test_disposable_pilot_has_no_host_writes(self):
        with patch.dict(os.environ,PACIFIC_TEST="1"),patch.object(n.subprocess,"run") as run,patch.object(n,"Manager") as manager:
            n.apply(["radio","wifi","off"])
            n.apply(["join","/ap",{},"example"])
            run.assert_not_called()
            manager.assert_not_called()

    def test_per_session_mount(self):
        command=["bwrap","--","shell"]
        with channel(command,"network",n.Controller()):
            path=Path(command[2])
            self.assertEqual(command[1],"--ro-bind")
            self.assertEqual(command[3],"/run/network")
            self.assertTrue((path/"request").is_fifo())
            self.assertEqual(path.stat().st_mode & 0o777,0o700)
        self.assertFalse(path.exists())

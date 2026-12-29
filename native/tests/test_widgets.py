import os
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.network.forecast import normalize,location_ids
from host.core.isolation import battery_inputs

class Sources(unittest.TestCase):
    def test_forecast_format(self):
        fixture=dict(current=dict(time="2026-10-01T17:15",temperature_2m=56,weather_code=3),
                     hourly=dict(time=[f"2026-10-01T{n}:00" for n in range(17,23)],
                                 temperature_2m=[56,55,54,54,53,52],weather_code=[3]*6),
                     daily=dict(temperature_2m_max=[59],temperature_2m_min=[43]))
        row=normalize([fixture],(0,),101).strip().split("\t")
        self.assertEqual(len(row),21)
        self.assertEqual(row[:9],["0","101","56","3","59","43","18","55","3"])
        with self.assertRaises(ValueError):
            normalize([fixture],(0,1),101)
        fixture["current"]["temperature_2m"]=float("inf")
        with self.assertRaises(ValueError):
            normalize([fixture],(0,),101)

    def test_local_week_and_hourly_chance(self):
        daily=dict(time=[f"2026-10-{n:02}" for n in range(1,8)],weather_code=[2]*7,
                   temperature_2m_max=[66]*7,temperature_2m_min=[44]*7)
        current=dict(time="2026-10-01T17:15",temperature_2m=56,weather_code=3,relative_humidity_2m=65,wind_speed_10m=13)
        hourly=dict(time=[f"2026-10-01T{n}:00" for n in range(17,23)],temperature_2m=[56]*6,
                    weather_code=[3]*6,precipitation_probability=[0,45,10,10,10,10])
        fixture=dict(current=current,hourly=hourly,daily=daily)
        data=normalize([fixture],(0,),123).strip().split("\t")
        self.assertEqual(len(data),52)
        self.assertEqual(data[21:28],["65","13","45","3","2","44","66"])
        self.assertEqual(data[24::4],list("3456012"))
        current["relative_humidity_2m"]=175
        with self.assertRaises(ValueError):
            normalize([fixture],(0,),123)

    def test_location_allowlist(self):
        with tempfile.TemporaryDirectory() as path:
            home=Path(path)
            options=home/"Weather.txt"
            for text in ("","0,0,0,0","0,1,2,-1","1,2,3,https://example.test","0,1,2,9999","0,1,2,3\n"):
                options.write_text(text)
                self.assertEqual(location_ids(home),())
            options.write_text("0,1,2,3")
            self.assertEqual(location_ids(home),(0,1,2,3))
            saved=home/"Preferences/org.pacific.weather.plist"
            saved.parent.mkdir()
            for places,result in ((None,(0,1,2,3)),(["4","5","6","7"],(4,5,6,7)),([],()),(["0","1","2","99"],()),([[],[],[],[]],()),(7,())):
                values={"celsius":True} if places is None else {"weatherPlaces":places}
                saved.write_bytes(plistlib.dumps({"version":1,"values":values},fmt=plistlib.FMT_BINARY))
                self.assertEqual(location_ids(home),result)
            saved.unlink()
            options.rename(home/"other")
            options.symlink_to(home/"other")
            self.assertEqual(location_ids(home),())

    def test_battery_fields(self):
        with tempfile.TemporaryDirectory() as path:
            folder=Path(path)
            self.assertEqual(battery_inputs(folder),[])
            for device,scope in (("Mouse","Device"),("System","System")):
                p=folder/device
                p.mkdir()
                for name,value in dict(type="Battery",scope=scope,capacity="76",status="Discharging").items():
                    (p/name).write_text(value)
            args=battery_inputs(folder)
            self.assertEqual(args,["--ro-bind",str(folder/"System/capacity"),"/run/power/level",
                                   "--ro-bind",str(folder/"System/status"),"/run/power/status"])

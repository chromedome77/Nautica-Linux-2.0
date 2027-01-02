"""Check the display-free Terminal route without starting a browser."""
from pathlib import Path
import runpy
import socket
import struct
from types import SimpleNamespace
import unittest
from unittest.mock import MagicMock, patch

api=runpy.run_path(str(Path(__file__).resolve().parents[1]/'host/apps/terminal_firefox.napp'))

class Firefox(unittest.TestCase):
    def request(self,message=b'firefox',uid=1000,program='/usr/lib/firefox/firefox'):
        listener=MagicMock()
        client=MagicMock()
        listener.accept.return_value=(client,None)
        client.getsockopt.return_value=struct.pack('3i',123,uid,1000)
        client.recv.return_value=message
        controller=MagicMock()
        controller.shared={'known':SimpleNamespace(argv=[program])}
        controller.launcher.return_value='firefox'
        controller.handle.return_value='started\n'
        with patch.dict(api['poll'].__globals__, listener=listener),patch('os.getuid',return_value=1000),patch('os.geteuid',return_value=1000),patch.dict('os.environ',PACIFIC_TEST='0'):
            api['poll'](controller,lambda:False)
        return controller,client

    def test_firefox(self):
        controller,client=self.request()
        self.assertEqual(controller.handle.call_args.args[0],b'open known')
        client.sendall.assert_called_once_with(b'accepted')

    def test_denied(self):
        for options in [dict(uid=999),dict(message=b'firefox --profile example'),dict(program='/tmp/firefox')]:
            controller,client=self.request(**options)
            controller.handle.assert_not_called()
            client.sendall.assert_called_once_with(b'denied')

if __name__=='__main__':unittest.main()

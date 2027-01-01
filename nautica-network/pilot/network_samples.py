"""Only loaded by the existing Pacific Pilot sample controller in a disposable Native copy."""
import os, socket

class Samples:
    def __init__(self):
        if os.getenv('PACIFIC_TEST')!='1' or os.getenv('PACIFIC_SAMPLES')!='1':
            raise RuntimeError('Needs a private test desktop')
        self.path=os.environ['NAUTICA_LAB_SOCKET']

    def handle(self,packet,stopped=lambda:False):
        if stopped():return ''
        if packet in (b'refresh',b'scan'):request=b'native'
        else:
            fields=packet.split(b'\t')
            if len(fields)!=3 or fields[1] not in (b'up',b'down'):
                return self.warning('Only connect and disconnect are available in the lab.')
            request=b'native\t'+packet
        try:
            with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as s:
                s.settimeout(4)
                s.connect(self.path)
                s.sendall(request)
                s.shutdown(socket.SHUT_WR)
                with s.makefile('rb') as f:reply=f.read(65537)
            if len(reply)<=65536 and reply.startswith(b'OK\nstatus\t'):
                return reply[3:].decode()
        except (OSError,UnicodeError):pass
        return self.warning('Lab unavailable or state changed. Refresh and try again.')

    @staticmethod
    def warning(note):return 'status\t'+'0'*24+'\tabsent\t0\t'+note+'\n'

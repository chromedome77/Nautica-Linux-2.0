import sys,tempfile,unittest
from pathlib import Path
from unittest.mock import Mock
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.files import file_handlers as f

class Handlers(unittest.TestCase):
    def test_precedence(self):
        config=Path(self.enterContext(tempfile.TemporaryDirectory()))/"pacific-mimeapps.list"
        def app(name,**fields):
            result=Mock()
            result.get_id.return_value=name+".desktop"
            result.get_string.side_effect=fields.get
            return result
        linux=app("viewer")
        swift=app("Ink",**{"X-Pacific-Converted":"true"})
        term=app("editor",Terminal="true")
        shell=app("local.pacific.TextEdit")
        def resolve(items,default=linux):
            return f.ordered("text/plain",default,items,config,lambda a:True)
        self.assertEqual(resolve([linux,swift,term]),[swift,linux])
        self.assertEqual(resolve([term,app("wine")]),[linux])
        self.assertEqual(resolve([term],None),[])
        config.write_text("[Default Applications]\\ntext/plain=viewer.desktop;\\n".replace("\\n","\n"))
        self.assertEqual(resolve([swift]),[linux,swift])
        init="[Default Applications]\ntext/plain=local.pacific.TextEdit.desktop\n"
        config.write_text(init)
        self.assertEqual(resolve([swift],shell),[swift,shell])
        config.write_text(init+"[Pacific Choices]\ntext/plain=local.pacific.TextEdit.desktop\n")
        self.assertEqual(resolve([swift],shell),[shell,swift])
        self.assertTrue(f.swift(app("org.pacific.WebBrowser")))
        self.assertTrue(f.swift(app("Other",**{"X-Pacific-Swift":"true"})))

"""Play through real Pacific windows in a temporary user account."""
from pacifickit.testing import AppTest
import json


class WordBoard(AppTest):
    @property
    def path(self):
        return self.app.stage.desk.home/'Library/Application Support/games.pawprint.LetterpressLane/match.json'

    def match(self):
        return json.loads(self.path.read_text())

    def point(self,row,col=None):
        x,y,w,h=next(q['box'] for q in self.app.stage.widgets()
                     if q['role']=='drawing area' and q.get('name','').startswith('Word board and rack'))
        ox,oy=self.app.origin()
        side=min(w,h/1.164)
        if col is None:
            a,b=.037+.926*(row+.5)/7,1.091
        else:
            a,b=.016+.968*(col+.5)/13,.016+.968*(row+.5)/13
        return round(ox+x+(w-side)/2+a*side),round(oy+y+(h-side*1.164)/2+b*side)

    def select(self,*pos):
        x,y=self.point(*pos)
        self.app.stage.desk("click",x=x,y=y)
        self.app.stage.desk("wait")

    def drag(self,source,target):
        x,y=self.point(*source)
        xx,yy=self.point(*target)
        self.app.stage.desk("drag",x=x,y=y,to_x=xx,to_y=yy,seconds=.32)
        self.app.stage.desk("wait")

    def press(self,title):
        self.app.button(title).click()

    def draft(self):
        self.select(7,4)
        for key in ('space','a','t'):
            self.app.key(key)
        self.app.text("RAT   ·   +4 points").wait()

    def test_draft_and_match_resume(self):
        self.draft()
        saved=self.match()
        self.assertEqual(saved["pending"],{'95':1,'108':0})
        self.app.relaunch()
        self.app.text("RAT   ·   +4 points").wait()
        self.assertEqual(self.match(),saved)
        self.press("Play word")
        self.app.text("Your turn").wait(8)
        played=self.match()
        self.assertEqual(played['scores'][0],4)
        self.assertEqual([t[0] for t in played['history']],[0,1])
        self.assertFalse(played['pending'])
        self.assertEqual(played['turn'],0)
        self.app.relaunch()
        self.app.text("Your turn").wait()
        self.assertEqual(played,self.match())
        self.press("View all")
        self.app.text("Move history").wait()
        self.app.text("RAT").wait()
        self.press("Done")

    def test_interrupted_opponent_finishes_once(self):
        self.draft()
        self.app.key('Return')
        self.app.relaunch()
        self.app.text('Your turn').wait(8)
        self.assertEqual([i[0] for i in self.match()['history']],[0,1])

    def test_illegal_placement_drag_and_recall(self):
        self.drag((1,),(0,0))
        self.press("Play word")
        self.app.text("Connect to a letter on the board.").wait()
        self.assertFalse(self.match()['history'])
        self.drag((0,0),(7,4))
        self.drag((0,),(8,4))
        self.app.text("RAT   ·   +4 points").wait()
        self.press("Recall")
        self.assertFalse(self.match()['pending'])
        self.assertFalse(self.app.button("Play word").enabled)
        self.select(1)
        self.select(7,4)
        self.assertEqual(self.match()['pending'],{"95":1})
        self.app.key("BackSpace")
        self.assertFalse(self.match()['pending'])
        self.drag((0,),(1,))
        self.assertEqual(self.match()['racks'][0][:2],['A','T'])
        self.press("Shuffle")
        self.assertCountEqual(self.match()['racks'][0],"TALPONS")

    def test_levels_and_replacement(self):
        self.draft()
        self.press('Opponent level')
        for level in ('High School Low','High School Medium','High School High',
                      'College Low','College Medium','College High'):
            self.press(level)
        self.app.picture("opponents")
        self.press("Apply level")
        self.app.text("Olive").wait()
        self.assertEqual(self.match()['rank'],5)
        self.app.relaunch()
        self.app.text("RAT   ·   +4 points").wait()
        self.assertEqual(self.match()['rank'],5)
        before=self.match()
        self.press("New game")
        self.press("Cancel")
        self.assertEqual(before,self.match())
        self.press("New game")
        self.press("High School Low")
        self.press("Start game")
        self.app.text("Rowan").wait()
        self.assertEqual(self.match()['rank'],0)
        self.assertFalse(self.match()['pending'])
        self.assertEqual(self.match()['scores'],[0,0])

    def test_swap_pass_and_help(self):
        self.press("How to play")
        self.app.text("Triple word").wait()
        self.press("Done")
        self.press("Pass")
        self.press("Cancel")
        self.assertEqual(self.match()['turn'],0)
        self.press("Pass")
        self.press("Pass turn")
        self.app.text("Your turn").wait(8)
        self.assertEqual(self.match()['history'][0][1],"Passed")
        self.press("Swap")
        self.select(0)
        self.press("Exchange 1")
        self.app.text("Your turn").wait(8)
        self.assertEqual(self.match()['history'][2][1],"Swapped 1")
        self.assertEqual(len(self.match()['racks'][0]),7)

    def test_undo_direction_and_keyboard_shortcuts(self):
        self.select(7,4)
        self.app.key('z')
        self.app.text("No Z left on your rack.").wait()
        self.app.key('a')
        self.app.key('ctrl+z')
        self.assertFalse(self.match()['pending'])
        self.app.key('Down')
        self.app.key('t')
        self.assertEqual(self.match()['pending'],{'108':0})
        self.app.key('Escape')
        self.assertFalse(self.match()['pending'])

    def test_finished_match_history_and_play_again(self):
        from game import Match
        completed=Match(first=True)
        completed.history=[[i%2,"Passed",0,("You","Rowan")[i%2]] for i in range(8)]
        for _ in range(4):
            completed.skip()
        completed.save(self.path)
        self.app.relaunch()
        self.app.text('Final score').wait()
        self.press('View all')
        self.app.text('1 of 2').wait()
        self.press('Older')
        self.app.text('2 of 2').wait()
        self.app.text('RIVER').wait()
        self.press('Newer')
        self.press('Done')
        self.press('Play again')
        self.press('Start game')
        self.app.text('Your turn').wait()
        self.assertFalse(self.match()['history'])
        self.assertFalse(self.match()['over'])

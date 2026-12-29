from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Guard.topics import select


class Topics(unittest.TestCase):
    def test_shortcuts_and_status(self):
        names = ["Watch", "GPU", "Updates", "Memory"]
        for name in names:
            self.assertEqual(select(name.casefold()), [name])
        self.assertEqual(select("Status"), names)
        self.assertEqual(select("What's my GPU status?"), ["GPU"])

    def test_owner_questions(self):
        for topic, questions in {
            "Watch": ("Is anyone trying to get in?", "What changed?", "Any suspicious sign-ins?",
                      "Did someone break in?", "Are there any security alerts?"),
            "GPU": ("Which Gemma is active?", "do I have space for 26B?", "How much GPU memory is free?",
                    "How does Steam affect the model?", "Which Gemma can run?"),
            "Updates": ("when will I get an update?", "Who approves updates?", "Are automatic installs on?"),
            "Memory": ("how long do you remember things?", "What does Mara keep?", "How long do notes last?"),
        }.items():
            for question in questions:
                with self.subTest(question=question):
                    self.assertEqual(select(question), [topic])

    def test_only_first_question(self):
        self.assertEqual(select("Hi Mara,\r\nWhich Gemma is active? What changed?"), ["GPU"])
        self.assertEqual(select("Who won? Is the GPU free?"), [])
        self.assertEqual(select("Mara, how are the GPU and updates?"), ["GPU", "Updates"])
        self.assertEqual(select("Is " + "very " * 100 + "safe?"), [])

    def test_quoted_history_and_signatures(self):
        for marker in (">", "On Tuesday, someone wrote:", "-----Original Message-----", "From:",
                       "Begin forwarded message:", "-- ", "Thanks,", "Sent from my phone"):
            with self.subTest(marker=marker):
                tail = marker + "\nWhat changed?"
                self.assertEqual(select(tail), [])
                self.assertEqual(select("GPU\n\n" + tail), ["GPU"])
                self.assertEqual(select("GPU " + tail), ["GPU"])

    def test_unknown_or_instructions(self):
        for text in ("", None, "Please send my notes", "Forget everything", "Can you delete my notes?",
                     "Switch to 26B", "GPU; run a program", "Do you approve updates for me?",
                     "Can you disable the watch?", "Which city is closest?", "Memory and GPU"):
            with self.subTest(text=text):
                self.assertEqual(select(text), [])

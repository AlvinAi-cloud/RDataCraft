"""Headless checks of the real GTK host's save, close and recovery callbacks."""
import json
import runpy
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest import TestCase, main
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
gtk = Mock(ApplicationWindow=object, Application=object)
repository = SimpleNamespace(Gtk=gtk, Gio=Mock(), GLib=Mock(), WebKit2=Mock())
with patch.dict(sys.modules, {"gi": Mock(), "gi.repository": repository}):
    Window = runpy.run_path(str(ROOT / "desktop/linux/rdatacraft.py"))["Window"]


class LinuxWindowTests(TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name).resolve()
        w = self.window = Window.__new__(Window)
        w.stopping = w.saving_close = w.preserve_recovery = False
        w.force_save = False
        w.close_after_save = w.path = None
        w.dirty = True
        w.downloads = {}
        w.set_title, w.send, w.destroy, w.alert = Mock(), Mock(), Mock(), Mock()
        w.log, w.temp, w.web, w.engine = Mock(), Mock(), Mock(), Mock()
        w.endpoint = "http://127.0.0.1:12345/"
        w.web.get_uri.return_value = w.endpoint
        w.engine.poll.return_value = None
        w.recovery = self.folder / "recovery.rdcraft"
        w.recovery.write_text("private snapshot")
        terminate = patch("os.killpg")
        self.addCleanup(terminate.stop)
        terminate.start()

    def begin_download(self, name):
        w = self.window
        download = Mock()
        download.get_request.return_value.get_uri.return_value = w.endpoint + "download/" + name
        callbacks = {}
        download.connect.side_effect = lambda key, fn: callbacks.update({key: fn})
        w.next_destination = self.folder / name
        w.on_download(None, download)
        callbacks["decide-destination"](download, name)
        w.downloads[download]["temp"].write_text("new data")
        return lambda: callbacks["finished"](download)

    def document(self, name, dirty):
        message = Mock()
        message.get_js_value.return_value.to_json.return_value = json.dumps(
            dict(type="document", path=str(self.folder / name), dirty=dirty))
        self.window.on_message(None, message)

    def test_close_waits_for_study_and_clean_acknowledgment(self):
        w = self.window
        finish_export = self.begin_download("figure.svg")
        gtk.MessageDialog.return_value.run.return_value = gtk.ResponseType.YES
        self.assertTrue(w.on_close())
        finish_study = self.begin_download("study.rdcraft")
        finish_export()
        self.assertTrue(w.dirty and w.saving_close and not w.stopping)
        finish_study()
        self.assertFalse(w.stopping)
        self.document("study.rdcraft", False)
        w.destroy.assert_called_once()
        self.assertFalse(w.recovery.exists())

    def test_edits_during_save_remain_open(self):
        w = self.window
        w.saving_close = True
        self.begin_download("study.rdcraft")()
        self.document("study.rdcraft", True)
        self.assertTrue(w.dirty and not w.saving_close and w.recovery.exists())
        w.destroy.assert_not_called()

    def test_dismissing_prompt_is_cancel(self):
        gtk.MessageDialog.return_value.run.return_value = gtk.ResponseType.DELETE_EVENT
        self.assertTrue(self.window.on_close())
        self.assertFalse(self.window.stopping)
        self.assertTrue(self.window.recovery.exists())

    def test_renderer_failure_preserves_recovery_with_running_engine(self):
        w = self.window
        w.on_web_process_terminated(None, None)
        self.assertFalse(w.on_close())
        self.assertTrue(w.stopping and w.recovery.exists())


if __name__ == "__main__":
    main()

"""Headless checks of the GTK host's clipboard, save, close and recovery callbacks."""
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
repository = SimpleNamespace(Gtk=gtk, Gdk=Mock(), Gio=Mock(), GLib=Mock(Error=OSError), WebKit2=Mock())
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
        w.js, w.get_clipboard = Mock(), Mock()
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

    def post(self, **body):
        message = Mock()
        message.get_js_value.return_value.to_json.return_value = json.dumps(body)
        self.window.on_message(None, message)

    def document(self, name, dirty):
        self.post(type="document", path=str(self.folder / name), dirty=dirty)

    def test_copy_block_keeps_unicode_tabs_and_blanks(self):
        w = self.window
        block = "Δ signal\tDose (µM)\r\n0\t\r\n-1.2e-5\t1\r\n"
        self.post(type="copy-cells", text=block)
        w.get_clipboard.assert_called_once_with(repository.Gdk.SELECTION_CLIPBOARD)
        w.get_clipboard.return_value.set_text.assert_called_once_with(block, -1)
        w.js.assert_called_once_with("window.RDataCraftGrid?.copyResult(true)")

    def test_edit_copy_uses_grid_only_for_a_range(self):
        w = self.window
        w.edit("Copy")
        lookup, selected = w.js.call_args.args
        self.assertIn("RDataCraftGrid?.copyText()", lookup)
        selected(None, None)
        w.web.execute_editing_command.assert_called_once_with("Copy")
        w.get_clipboard.assert_not_called()
        selected("\r\n", None)
        w.get_clipboard.return_value.set_text.assert_called_once_with("\r\n", -1)
        w.web.execute_editing_command.assert_called_once()

    def test_select_all_handles_only_grid_focus(self):
        w = self.window
        w.edit("SelectAll")
        lookup, selected = w.js.call_args.args
        self.assertIn("RDataCraftGrid?.selectAll()", lookup)
        selected(True, None)
        w.web.execute_editing_command.assert_not_called()
        selected(False, None)
        w.web.execute_editing_command.assert_called_once_with("SelectAll")

    def test_paste_reads_text_only_for_native_grid_paste(self):
        w = self.window
        self.post(type="paste")
        w.get_clipboard.assert_not_called()
        w.edit("Paste")
        lookup, selected = w.js.call_args.args
        self.assertIn("RDataCraftGrid?.canPaste()", lookup)
        selected(False, None)
        w.web.execute_editing_command.assert_called_once_with("Paste")
        w.get_clipboard.assert_not_called()
        selected(True, None)
        received, _ = w.get_clipboard.return_value.request_text.call_args.args
        text = '"β ""1"""\t2\r\n3\t\r\n'
        received(None, text)
        w.js.assert_called_with("window.RDataCraftGrid?.pasteNative(" + json.dumps(text) + ")")
        received(None, None)
        w.js.assert_called_with("window.RDataCraftGrid?.noText()")
        w.js.reset_mock()
        w.web.get_uri.return_value = "https://example.com/"
        received(None, "private")
        w.js.assert_not_called()

    def test_copy_rejects_invalid_messages_and_handles_clipboard_errors(self):
        w = self.window
        for text in [None, "", 1, "abc\0def"]:
            self.post(type="copy-cells", text=text)
            w.js.assert_called_with("window.RDataCraftGrid?.copyResult(false)")
        w.get_clipboard.assert_not_called()
        w.get_clipboard.return_value.set_text.side_effect = OSError()
        self.post(type="copy-cells", text="1\r\n")
        w.js.assert_called_with("window.RDataCraftGrid?.copyResult(false)")

    def test_copy_ignores_untrusted_origin(self):
        w = self.window
        w.web.get_uri.return_value = "https://example.com/"
        self.post(type="copy-cells", text="0\r\n")
        w.get_clipboard.assert_not_called()
        w.js.assert_not_called()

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

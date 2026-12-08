"""Exercise the compiled handler over loopback, without a public tunnel."""
import base64
import concurrent.futures
import contextlib
import hashlib
import http.client
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from urllib.parse import quote, urlsplit

DRIVER = str(Path(sys.argv.pop(1)).resolve())
HARNESS = Path(__file__).with_name("session.tcl").resolve()

@contextlib.contextmanager
def session(mode, selection, switch_folder=None):
    env = dict(os.environ, QROPEN_MODE=mode, QROPEN_SELECTION=str(selection))
    if switch_folder is not None:
        env["QROPEN_SWITCH_FOLDER"] = str(switch_folder)
    with subprocess.Popen([DRIVER, str(HARNESS)], env=env, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as proc:
        try:
            url = urlsplit(proc.stdout.readline().strip())
            if not url.port:
                raise RuntimeError("Driver failed to start")
            if switch_folder is None:
                yield url
            else:
                def switch():
                    proc.stdin.write("switch\n")
                    proc.stdin.flush()
                    return urlsplit(proc.stdout.readline().strip())

                yield url, switch
        finally:
            proc.communicate("\n", timeout=15)
            if proc.returncode:
                raise RuntimeError(f"Driver exited with {proc.returncode}")

def req(url, method="GET", route="", data=None, headers=None):
    conn = http.client.HTTPConnection(url.hostname, url.port, timeout=5)
    try:
        conn.request(method, url.path + route, data, headers or {})
        response = conn.getresponse()
        return response.status, response.read()
    finally:
        conn.close()

class Transfers(unittest.TestCase):
    def test_shared_folder_transfers_in_both_directions(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            picture = root / "Travel & caffè 100%.jpg"
            picture.write_bytes(b"synthetic-photo")
            (root / "already-uploading.part").write_bytes(b"partial")
            (root / "folder").mkdir()
            (root / "folder" / "nested.txt").write_bytes(b"nested")
            with session("shared", root) as url:
                self.assertRegex(url.path, r"^/[a-zA-Z0-9_-]{32}/$")
                status, page = req(url)
                self.assertEqual(status, 200)
                self.assertIn(b"Send to computer", page)
                self.assertIn(b"Download from computer", page)
                self.assertIn("Travel &amp; caffè 100%.jpg".encode(), page)
                self.assertNotIn(b"already-uploading", page)
                self.assertNotIn(b"nested.txt", page)
                self.assertEqual(req(url, route="files/" + quote(picture.name)),
                                 (200, b"synthetic-photo"))
                conn = http.client.HTTPConnection(url.hostname, url.port, timeout=5)
                try:
                    conn.request("GET", url.path)
                    response = conn.getresponse()
                    csp = response.getheader("Content-Security-Policy")
                    self.assertNotIn("unsafe-inline", csp)
                    for tag in (b"style", b"script"):
                        inline = re.search(rb"<" + tag + rb">(.*?)</" + tag + rb">",
                                           page, re.S).group(1)
                        digest = base64.b64encode(hashlib.sha256(inline).digest()).decode()
                        self.assertIn("'sha256-" + digest + "'", csp)
                finally:
                    conn.close()
                for payload in (b"first photo", b"second photo"):
                    self.assertEqual(req(url, "POST", "upload", payload,
                                         {"X-Filename": quote(picture.name)})[0], 201)
                self.assertEqual(picture.read_bytes(), b"synthetic-photo")
                accepted = root / "Travel & caffè 100% (1).jpg"
                self.assertEqual(req(url, route="files/" + quote(accepted.name)),
                                 (200, b"first photo"))
                self.assertIn(b"(2).jpg", req(url)[1])
                self.assertEqual(req(url._replace(path="/wrong/"))[0], 404)

    def test_shared_folder_switch_reuses_link(self):
        with tempfile.TemporaryDirectory() as tmp:
            first = Path(tmp) / "first"
            second = Path(tmp) / "second"
            first.mkdir()
            second.mkdir()
            (first / "before.txt").write_bytes(b"before")
            (second / "after.txt").write_bytes(b"after")
            with session("shared", first, second) as (url, switch):
                self.assertIn(b"before.txt", req(url)[1])
                self.assertEqual(switch(), url)
                self.assertEqual(req(url, route="files/before.txt")[0], 404)
                self.assertEqual(req(url, route="files/after.txt"), (200, b"after"))
                self.assertEqual(req(url, "POST", "upload", b"from a phone",
                                     {"X-Filename": "received.txt"})[0], 201)
                self.assertFalse((first / "received.txt").exists())
                self.assertEqual((second / "received.txt").read_bytes(), b"from a phone")


    def test_scoped_download_and_revocation(self):
        with tempfile.TemporaryDirectory() as tmp:
            chosen = Path(tmp, "my résumé.txt")
            chosen.write_bytes(b"selected")
            Path(tmp, "private.txt").write_text("private")
            with session("send", chosen) as url:
                self.assertEqual(req(url, route="files/0"), (200, b"selected"))
                self.assertNotIn(b"private", req(url, route="items")[1])
                self.assertEqual(req(url, route="files/1")[0], 404)
                self.assertEqual(req(url, "POST", "upload", b"x")[0], 404)
                self.assertEqual(req(url._replace(path="/wrong/"))[0], 404)
            with self.assertRaises(OSError):
                req(url)
            with session("send", chosen) as new:
                self.assertNotEqual(url.path, new.path)
                self.assertEqual(req(new._replace(path=url.path))[0], 404)

    def test_parallel_duplicates_and_private_inbox(self):
        with tempfile.TemporaryDirectory() as tmp, session("receive", tmp) as url:
            root = Path(tmp)
            (root / "photo.jpg").write_bytes(b"original")
            contents = [bytes([n]) * 310000 for n in range(8)]
            def send(payload):
                return req(url, "POST", "upload", payload, {"X-Filename":"photo.jpg"})[0]
            with concurrent.futures.ThreadPoolExecutor(4) as pool:
                self.assertEqual(list(pool.map(send, contents)), [201]*len(contents))
            self.assertEqual((root / "photo.jpg").read_bytes(), b"original")
            self.assertEqual({p.read_bytes() for p in root.iterdir()}, {b"original", *contents})
            self.assertEqual(req(url, route="items"), (200, b"receive\n"))
            self.assertEqual(req(url, route="files/0")[0], 404)

    def test_failed_inputs_and_interrupted_upload(self):
        with tempfile.TemporaryDirectory() as tmp, session("receive", tmp) as url:
            for name in ("../escape", "LPT1.txt", ".hidden", "a\\b", "a:b"):
                self.assertEqual(req(url,"POST","upload",b"x",{"X-Filename":quote(name)})[0],400)
            self.assertEqual(req(url,"POST","upload",b"",{"Content-Length":"100000001"})[0],413)
            conn = http.client.HTTPConnection(url.hostname,url.port,timeout=5)
            conn.request("POST",url.path+"upload",b"short",{"Content-Length":"100","X-Filename":"short"})
            conn.sock.shutdown(1)
            self.assertNotEqual(conn.getresponse().status,201)
            conn.close()
            self.assertEqual(list(Path(tmp).iterdir()),[])
            self.assertEqual(req(url,"POST","upload",b"",{"X-Filename":quote("caffè.txt")})[0],201)
            self.assertTrue(Path(tmp, "caffè.txt").exists())

if __name__ == "__main__":
    unittest.main(verbosity=2)

"""Compare the two HTTP downloads on the same host. Run from Native/."""
import argparse
import http.client
from http.server import ThreadingHTTPServer
import multiprocessing
import os
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Python"))
from qropen import make_handler

def measure(url, expected, runs):
    samples = []
    for _ in range(runs + 1):
        conn = http.client.HTTPConnection(url.hostname, url.port, timeout=30)
        t = time.perf_counter()
        conn.request("GET", url.path)
        response = conn.getresponse()
        size = 0
        while block := response.read(65536):
            size += len(block)
        elapsed = time.perf_counter() - t
        conn.close()
        if response.status != 200 or size != expected:
            raise RuntimeError("Incomplete download")
        samples.append(size / 2**20 / elapsed)
    return statistics.median(samples[1:])

def serve_baseline(folder, control):
    with ThreadingHTTPServer(("127.0.0.1", 0), make_handler(folder, "bench")) as server:
        control.send(server.server_port)
        server.serve_forever()

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("driver", type=Path)
    parser.add_argument("--mib", type=int, default=64)
    parser.add_argument("--runs", type=int, default=7)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        f = Path(tmp, "sample.bin")
        with f.open("wb") as stream:
            stream.truncate(args.mib * 2**20)
        env = dict(os.environ, QROPEN_MODE="send", QROPEN_SELECTION=str(f))
        with subprocess.Popen([str(args.driver.resolve()), str(Path(__file__).with_name("session.tcl"))],
                              env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as proc:
            try:
                native = urlsplit(proc.stdout.readline().strip() + "files/0")
                ctx = multiprocessing.get_context("spawn")
                receive, send = ctx.Pipe(duplex=False)
                baseline = ctx.Process(target=serve_baseline, args=(f.parent, send))
                baseline.start()
                try:
                    if not receive.poll(10):
                        raise RuntimeError("Python baseline failed to start")
                    port = receive.recv()
                    python = urlsplit(f"http://127.0.0.1:{port}/bench/files/sample.bin")
                    for name,url in (("Python",python),("C",native)):
                        print(f"{name}: {measure(url, f.stat().st_size, args.runs):.1f} MiB/s")
                finally:
                    baseline.terminate()
                    baseline.join()
                    send.close()
                    receive.close()
            finally:
                proc.communicate("\n", timeout=15)

if __name__ == "__main__":
    main()

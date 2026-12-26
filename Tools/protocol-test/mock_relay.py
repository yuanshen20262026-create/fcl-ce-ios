#!/usr/bin/env python3
"""FCL-CE iOS 红石中继主机侧协议：本地模拟中继（供 CI 回环自测使用）。

模拟三部分：
1. 控制端口（随机本地端口）：接受控制连接，校验 create_tunnel 事件，回复
   {"state":200,"port":25599,"uuid":"11111111-..."} + 0x00，随后下发 heartbeat 与 new_joiner；
2. 数据端口（随机本地端口）：接受数据连接，校验 "<uuid> <join_id>\\n" 握手，回复 "200\\n"，
   发送 "ping-from-joiner"，并等待回程 "pong-from-game"；
3. 本地游戏端口（随机本地端口）：充当地游戏服务，接收 "ping-from-joiner" 并回复 "pong-from-game"。

用法：python3 mock_relay.py --result <path> [--ports <path>] [--timeout <sec>]
退出码 0 = 全部校验通过，非 0 = 失败/超时。
"""
import argparse
import json
import os
import socket
import sys
import threading
import time


def _make_listener():
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind(("127.0.0.1", 0))
    sock.listen(5)
    return sock


def _atomic_write_json(path, payload):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False)
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(tmp, path)


def serve(result_path, ports_path, timeout):
    ctl = _make_listener()
    dat = _make_listener()
    game = _make_listener()
    ports = {
        "control": ctl.getsockname()[1],
        "data": dat.getsockname()[1],
        "game": game.getsockname()[1],
    }
    if ports_path:
        _atomic_write_json(ports_path, ports)
    print(json.dumps(ports), flush=True)

    res = {"ok": False, "checks": {}, "error": None}
    stop = [False]

    def log(key, value=None):
        res["checks"][key] = True if value is None else value

    def fail(message):
        res["error"] = message

    def write_result():
        res["ok"] = (
            res["error"] is None
            and len(res["checks"]) >= 4
            and all(value is True for value in res["checks"].values())
        )
        _atomic_write_json(result_path, res)

    def ctl_loop():
        try:
            ctl.settimeout(timeout)
            conn, _ = ctl.accept()
            conn.settimeout(timeout)
            buf = b""
            while b"\x00" not in buf:
                chunk = conn.recv(4096)
                if not chunk:
                    fail("ctl closed before create_tunnel")
                    return
                buf += chunk
            frame, _rest = buf.split(b"\x00", 1)
            message = json.loads(frame.decode("utf-8"))
            log("create_tunnel_event", message == {"event": "create_tunnel", "mode": "frp:tcp"})
            conn.sendall(
                b'{"state":200,"port":25599,"uuid":"11111111-1111-1111-1111-111111111111"}\x00'
            )
            time.sleep(0.25)
            conn.sendall(b'{"event":"heartbeat"}\x00')
            conn.sendall(
                b'{"event":"new_joiner","join_id":"22222222-2222-2222-2222-222222222222",'
                b'"address":"198.51.100.7:45678"}\x00'
            )
            end = time.time() + timeout
            while time.time() < end and not stop[0]:
                try:
                    chunk = conn.recv(1024)
                    if not chunk:
                        break
                except socket.timeout:
                    continue
                except OSError:
                    break
            conn.close()
        except Exception as exc:  # noqa: BLE001
            fail("ctl: " + repr(exc))

    def dat_loop():
        conn = None
        try:
            dat.settimeout(timeout)
            conn, _ = dat.accept()
            conn.settimeout(timeout)
            buf = b""
            while b"\n" not in buf:
                chunk = conn.recv(4096)
                if not chunk:
                    fail("dat closed before handshake")
                    return
                buf += chunk
            line, _rest = buf.split(b"\n", 1)
            log(
                "handshake",
                line
                == b"11111111-1111-1111-1111-111111111111 22222222-2222-2222-2222-222222222222",
            )
            conn.sendall(b"200\n")
            time.sleep(0.1)
            conn.sendall(b"ping-from-joiner")
            got = b""
            end = time.time() + timeout
            while b"pong-from-game" not in got and time.time() < end:
                chunk = conn.recv(4096)
                if not chunk:
                    break
                got += chunk
            log("echo_roundtrip", b"pong-from-game" in got)
        except Exception as exc:  # noqa: BLE001
            fail("dat: " + repr(exc))
        finally:
            if conn is not None:
                try:
                    conn.close()
                except OSError:
                    pass
            write_result()
            stop[0] = True

    def game_loop():
        try:
            game.settimeout(0.5)
            while not stop[0]:
                try:
                    conn, _ = game.accept()
                except socket.timeout:
                    continue
                except OSError:
                    break
                conn.settimeout(timeout)
                buf = b""
                while b"ping-from-joiner" not in buf:
                    chunk = conn.recv(4096)
                    if not chunk:
                        break
                    buf += chunk
                if b"ping-from-joiner" in buf:
                    log("game_received_payload")
                    conn.sendall(b"pong-from-game")
                conn.close()
        except Exception as exc:  # noqa: BLE001
            fail("game: " + repr(exc))

    for target in (ctl_loop, dat_loop, game_loop):
        threading.Thread(target=target, daemon=True).start()

    end = time.time() + timeout + 2
    while time.time() < end:
        try:
            with open(result_path, "r", encoding="utf-8") as handle:
                if json.load(handle).get("ok"):
                    break
        except Exception:  # noqa: BLE001
            pass
        time.sleep(0.1)
    try:
        with open(result_path, "r", encoding="utf-8") as handle:
            final = json.load(handle)
    except Exception as exc:  # noqa: BLE001
        final = {"ok": False, "error": "no result: " + repr(exc)}
        _atomic_write_json(result_path, final)
    print("RESULT", json.dumps(final, ensure_ascii=False), flush=True)
    if final.get("ok"):
        # 给客户端留出窗口主动调用 stop()，避免控制连接先因本进程退出而关闭。
        time.sleep(2.0)
    sys.exit(0 if final.get("ok") else 1)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--result", required=True)
    parser.add_argument("--ports", default=None)
    parser.add_argument("--timeout", type=float, default=8.0)
    args = parser.parse_args()
    serve(args.result, args.ports, args.timeout)


if __name__ == "__main__":
    main()

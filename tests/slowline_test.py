"""tools/slowline against a small echo server: delay, silence, cuts and the count of round trips."""
import os
import socket
import subprocess
import sys
import threading
import time

fails = total = 0
got = []                       # what the server received


def check(name, ok):
    global fails, total
    total += 1
    if not ok:
        fails += 1
        print('FAIL:', name)


def echo(conn):
    try:
        while True:
            data = conn.recv(4096)
            if not data:
                break
            got.append(data)
            conn.sendall(data)
    except OSError:
        pass
    conn.close()


def accept(srv):
    while True:
        conn, _ = srv.accept()
        threading.Thread(target=echo, args=(conn,), daemon=True).start()


def answer(c, timeout=2.0):
    """the bytes that come back; b'' when the line is broken; None when nothing comes"""
    c.settimeout(timeout)
    try:
        return c.recv(4096)
    except socket.timeout:
        return None
    except OSError:
        return b''


srv = socket.socket()
srv.bind(('127.0.0.1', 0))
srv.listen()
threading.Thread(target=accept, args=(srv,), daemon=True).start()

tool = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'tools', 'slowline')
relay = subprocess.Popen([sys.executable, '-I', tool, '--to', '127.0.0.1:%d' % srv.getsockname()[1]],
                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
port = int(relay.stdout.readline().split()[1])


def say(command):
    relay.stdin.write(command + '\n')
    relay.stdin.flush()
    return relay.stdout.readline().strip()


def connect():
    return socket.create_connection(('127.0.0.1', port), timeout=2)


def round_trip(c, data):
    start = time.monotonic()
    c.sendall(data)
    return answer(c), time.monotonic() - start


try:
    c = connect()
    check('passes through', round_trip(c, b'one')[0] == b'one')
    check('passes through again', round_trip(c, b'two')[0] == b'two')
    check('two round trips', say('count') == 'count 2')
    say('reset')
    check('count reset', say('count') == 'count 0')

    say('delay 200')
    back, took = round_trip(c, b'slow')
    check('delayed: same bytes', back == b'slow')
    check('delayed: by the round trip given', 0.19 <= took < 1.0)
    say('delay 0')

    say('silent')
    del got[:]
    c.sendall(b'held')
    check('silent: no answer, not closed', answer(c, 0.3) is None)
    check('silent: the server gets nothing', got == [])
    say('restore')
    check('restored: what was held arrives', answer(c) == b'held')

    say('cut')
    check('cut: the line breaks', answer(c) == b'')
    d = connect()
    check('cut: new connections refused', answer(d) == b'')
    say('restore')

    c = connect()
    say('cut-before COMMIT')
    check('other words pass', round_trip(c, b'BEGIN')[0] == b'BEGIN')
    del got[:]
    check('cut before: the line breaks', round_trip(c, b'COMMIT')[0] == b'')
    time.sleep(0.2)
    check('cut before: the server never got it', got == [])

    c = connect()
    say('cut-after COMMIT')
    del got[:]
    check('cut after: the line breaks', round_trip(c, b'COMMIT')[0] == b'')
    time.sleep(0.2)
    check('cut after: the server got it', got == [b'COMMIT'])

    check('the next connection is whole again', round_trip(connect(), b'COMMIT')[0] == b'COMMIT')
    check('an unknown command is said so', say('nonsense').startswith('error'))
finally:
    relay.stdin.close()
    try:
        check('ends with its input', relay.wait(5) == 0)
    except subprocess.TimeoutExpired:
        relay.kill()
        check('ends with its input', False)

print('slowline: %d/%d checks passed' % (total - fails, total))
sys.exit(1 if fails else 0)

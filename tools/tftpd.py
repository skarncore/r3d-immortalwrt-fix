#!/usr/bin/env python3
"""Minimal read-only TFTP server (RFC 1350, RRQ only).

Used to hand the initramfs image to the R3D U-Boot over Ethernet.
U-Boot has no USB/FAT support on this board, so TFTP is the only channel.

Usage (port 69 needs root):
    sudo python3 tools/tftpd.py /path/to/images
    python3 tools/tftpd.py /path/to/images 6969   # unprivileged test port

Every request is printed, so you can see whether U-Boot actually asked
for the file.
"""
import os
import socket
import struct
import sys
import time

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else '.')
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 69


def log(msg):
    print(time.strftime('[%H:%M:%S] ') + msg, flush=True)


def parse_opts(parts):
    opts = {}
    for i in range(0, len(parts) - 1, 2):
        if parts[i]:
            opts[parts[i].decode().lower()] = parts[i + 1].decode()
    return opts


def serve(sock, data, addr):
    opcode = struct.unpack('>H', data[:2])[0]
    if opcode != 1:
        return
    fields = data[2:].split(b'\x00')
    name = fields[0].decode()
    opts = parse_opts(fields[2:])
    path = os.path.join(ROOT, name.lstrip('/'))
    log('RRQ %s from %s:%d %s' % (name, addr[0], addr[1], opts or ''))
    if not os.path.isfile(path):
        sock.sendto(struct.pack('>HH', 5, 1) + b'File not found\x00', addr)
        log('  no such file: %s' % path)
        return

    blksize = 512
    try:
        blksize = max(8, min(int(opts.get('blksize', 512)), 65464))
    except ValueError:
        pass

    ts = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    ts.bind(('', 0))
    ts.settimeout(3)

    if opts:
        oack = struct.pack('>H', 6)
        for k, v in opts.items():
            val = str(blksize) if k == 'blksize' else v
            oack += k.encode() + b'\x00' + val.encode() + b'\x00'
        ts.sendto(oack, addr)
        try:
            ts.recvfrom(1024)
        except socket.timeout:
            ts.close()
            return

    size = os.path.getsize(path)
    block = 1
    t0 = time.time()
    with open(path, 'rb') as f:
        while True:
            chunk = f.read(blksize)
            pkt = struct.pack('>HH', 3, block & 0xFFFF) + chunk
            for _ in range(6):
                ts.sendto(pkt, addr)
                try:
                    ack, _ = ts.recvfrom(1024)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', ack[:4])[0] == 4 and struct.unpack('>H', ack[2:4])[0] == (block & 0xFFFF):
                    break
                if struct.unpack('>HH', ack[:4])[0] == 5:
                    log('  client error, aborting')
                    ts.close()
                    return
            else:
                log('  no ACK for block %d, aborting' % block)
                ts.close()
                return
            block += 1
            if len(chunk) < blksize:
                break
    dt = time.time() - t0
    log('  sent %d bytes in %.1f s (%.0f KB/s)' % (size, dt, size / 1024 / max(dt, 0.001)))
    ts.close()


def main():
    if not os.path.isdir(ROOT):
        sys.exit('no such directory: %s' % ROOT)
    log('TFTP server: root %s, UDP port %d' % (ROOT, PORT))
    log('files: %s' % ', '.join(sorted(os.listdir(ROOT))[:10]))
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        sock.bind(('0.0.0.0', PORT))
    except PermissionError:
        sys.exit('port %d needs root: sudo python3 %s %s' % (PORT, sys.argv[0], ROOT))
    log('waiting for requests from U-Boot (Ctrl+C to stop)')
    while True:
        data, addr = sock.recvfrom(2048)
        try:
            serve(sock, data, addr)
        except Exception as exc:  # one bad request must not kill the server
            log('exception: %r' % (exc,))


if __name__ == '__main__':
    main()

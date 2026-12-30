"""Isolated test fixture. Imports a user-supplied Tianan server checkout, never its default database."""
import argparse
import io
import json
from pathlib import Path
import secrets
import ssl
import sys
import tempfile
import threading

from PIL import Image, ImageDraw

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("server", type=Path, help="Local path to tianan-server")
parser.add_argument("--port", type=int, default=0, help="Loopback port, defaults to an unused port")
parser.add_argument("--tls", type=Path, help="Local throwaway server.pem and server.key directory for HTTPS tests")
parser.add_argument("--extended", action="store_true", help="Add another course with a multi-batch paper")
args = parser.parse_args()
source = (args.server / "ip-gateway").resolve(strict=True)
sys.path.insert(0, str(source))
import admin
import identity
import media
import mobile
import registry


def setup(db, course):
    # Synthetic test pattern for the image endpoint (one quarter shaded).
    buf = io.BytesIO()
    tile = Image.new("RGB", (432, 112), "#FFFFFF")
    draw = ImageDraw.Draw(tile)
    for i in range(4):
        draw.rounded_rectangle((i * 108 + 5, 5, i * 108 + 103, 105), 15,
                               "#067568" if not i else "#E1F2EF", "#067568", 3)
    tile.save(buf, "PNG")
    with db:
        operator = identity.create(db, "operator", secrets.token_hex(32), "admin")
        image = media.upload(db, operator, dict(parent=course, code="", file=buf.getvalue()),
                             media.encode(buf.getvalue()))
    paper = registry.read(source / "paper.example.json")
    paper.update(title="百分数与比例", desc="从图形到数值，练习百分数、分数和比例的换算。")
    paper["questions"][0].update(stem="图中深色区域占整体的百分之几？{{img:1}}", stemImages=[dict(id=image["id"])])
    paper["questions"].extend([
        dict(id="q002", type="multiple", stem="哪些数等于 0.5？", options=["50%", "1/2", "5%"], answer=["A", "B"]),
        dict(id="q003", type="judge", stem="所有百分数都小于 100%。", options=["正确", "错误"], answer=["B"]),
        dict(id="q004", type="fill", stem="25% 化为最简分数是 ___。", options=[], answer=[], reference="1/4"),
        dict(id="q005", type="short", stem="如何把小数转为百分数？", options=[], answer=[],
             reference="把小数乘以 100，再加上百分号。")
    ])
    admin.action(db, "save", dict(parent=course, data=paper, imageSupport=1), actor=operator)
    admin.action(db, "save", dict(parent=course, data=registry.read(source / "paper.example.json")))


with tempfile.TemporaryDirectory(prefix="tianan-mobile-") as folder:
    database = Path(folder) / "sample.sqlite3"
    admin.initialize(database)
    mobile.initialize(database)
    db = mobile.connection(database)
    try:
        with db:
            school = admin.folder(db, "", "示例大学")
            major = admin.folder(db, school, "数据科学")
            term = admin.folder(db, major, "", "T20261")
            course = admin.folder(db, term, "统计基础")
        setup(db, course)
        if args.extended:
            with db:
                more = admin.folder(db, term, "比例换算")
            paper = registry.read(source / "paper.example.json")
            paper.update(title="分数与小数训练", desc="分批规划测试", questions=[
                dict(id="unit%03d" % i, type="single", stem="小数 %.2f 表示百分之几？" % (i / 100),
                     options=["%d%%" % i, "%d%%" % (i+1), "%d%%" % (i+2)], answer=["A"],
                     analysis="小数乘以一百，添上百分号。") for i in range(1, 102)
            ])
            admin.action(db, "save", dict(parent=more, data=paper))
    finally:
        db.close()
    mobile.Handler.log_request = lambda *_: None
    with mobile.make_server(database, args.port) as http:
        assert http.server_address[0] == "127.0.0.1"
        if args.tls:
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            context.load_cert_chain(args.tls / "server.pem", args.tls / "server.key")
            http.socket = context.wrap_socket(http.socket, server_side=True)
        worker = threading.Thread(target=http.serve_forever, args=(0.05,), daemon=True)
        worker.start()
        print(json.dumps({"port": http.server_port}), flush=True)
        try:
            sys.stdin.readline()
        finally:
            http.shutdown()
            worker.join()

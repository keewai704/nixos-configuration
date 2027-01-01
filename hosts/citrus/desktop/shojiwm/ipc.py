import json
import os
import socket
import sys

if len(sys.argv) not in (2, 3):
    sys.exit("usage: shojiwm-ipc METHOD [JSON]")

path = os.path.join(
    os.environ["XDG_RUNTIME_DIR"],
    f"shojiwm-{os.environ['WAYLAND_DISPLAY']}.sock",
)
request = {"id": 1, "method": sys.argv[1]}
if len(sys.argv) == 3:
    request["params"] = json.loads(sys.argv[2])

with socket.socket(socket.AF_UNIX) as connection:
    connection.settimeout(10)
    connection.connect(path)
    connection.sendall(json.dumps(request).encode() + b"\n")
    for line in connection.makefile(encoding="utf-8"):
        answer = json.loads(line)
        if answer.get("id") != 1:
            continue
        if "error" in answer:
            sys.exit(answer["error"])
        print(json.dumps(answer.get("result"), ensure_ascii=False))
        break
    else:
        sys.exit("ShojiWM closed the connection")

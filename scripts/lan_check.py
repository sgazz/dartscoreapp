"""Exercise an isolated preview only. Creates a synthetic account and match."""
import json
import ssl
import sys
from uuid import uuid4
import httpx
from websockets.sync.client import connect

if len(sys.argv) != 3 or sys.argv[2] != "--isolated-dartcheck":
    sys.exit("Usage: python scripts/lan_check.py CA.crt --isolated-dartcheck")
origin = "https://192.168.2.2:18443"
ctx = ssl.create_default_context(cafile=sys.argv[1])
def client():
    return httpx.Client(base_url=origin + "/api/v1/", verify=ctx, trust_env=False,
                        headers={"X-Dart-Client": "1", "Origin": origin})

def post(c, path, data=None):
    return c.post(path, json=data).raise_for_status().json()

with client() as c, client() as tv:
    post(c, "auth/register", dict(name=str(uuid4()), password=str(uuid4())))
    s = post(c, "matches", dict(names=["Demo"], legs=1))
    mid = s["matchId"]
    code = post(tv, "displays")
    did = post(c, "displays/pair/"+mid, code)["id"]
    assert tv.get("matches").status_code == 401
    with connect(origin.replace("https", "wss")+"/api/v1/ws/display", ssl=ctx,
                 origin=origin, proxy=None, additional_headers={"Cookie":"tv="+tv.cookies["tv"]}) as ws:
        assert json.loads(ws.recv(timeout=5))["state"] == s
        for kind, value, multiplier, checkout in [
            ("visit",180,1,[]), ("remaining",170,1,["T20","T20","Bull"]),
            ("dart",20,3,["T20","Bull"]), ("dart",20,3,["Bull"]), ("dart",25,2,[])]:
            data = dict(base=s["revision"],op=str(uuid4()),action=dict(kind=kind,value=value,multiplier=multiplier))
            s = post(c,"matches/"+mid+"/events",data)
            for attempt in range(5):
                if json.loads(ws.recv(timeout=5))["state"] == s:
                    break
            else:
                raise RuntimeError("TV state mismatch")
            print(s["revision"],s["status"],s["checkout"])
            assert s["checkout"] == checkout
        assert s["status"] == "completed"
        c.delete("displays/"+did).raise_for_status()
        assert tv.get("screen").json() == {"revoked":True}
        print("Display revoked")

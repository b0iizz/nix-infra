"""Logins at the University of Augsburg for the generators in uni-augsburg.nix.

    uni-augsburg.py eduroam                  eap-config XML of a new geteduroam certificate
    uni-augsburg.py eap p12|pass|ca SERVER   one part of that XML (read on stdin), written to stdout;
                                             fails unless the XML names SERVER as RADIUS server
    uni-augsburg.py vpn BASE ROUTES PROTO    an eduVPN config (PROTO openvpn|wireguard) that routes only
                                             ROUTES (comma separated CIDRs); UNI_VPN_PROFILE picks a
                                             profile id, else the first that offers PROTO

The login is OAuth 2 with PKCE in the browser, answered on a port of 127.0.0.1.
Both servers only accept the client ids of the official apps, so this uses
theirs: `app.geteduroam.sh` (geteduroam-cli) and `org.eduvpn.app.linux`
(eduvpn-client). Stdout carries the secret only; prompts go to stderr.
"""

import base64
import hashlib
import http.server
import ipaddress
import json
import os
import secrets
import ssl
import subprocess
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

GETEDUROAM = "https://geteduroam.rz.uni-augsburg.de/"


def say(*a):
    print(*a, file=sys.stderr)


def fetch(url, data=None, headers=None):
    req = urllib.request.Request(url, data=data, headers=headers or {})
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.read().decode()


def oauth(auth_url, token_url, client_id, scope, path):
    """Authorization code grant with PKCE; returns the access token."""
    verifier = secrets.token_urlsafe(64)
    challenge = (
        base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest())
        .rstrip(b"=")
        .decode()
    )
    state = secrets.token_urlsafe(16)
    got = {}

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            u = urllib.parse.urlparse(self.path)
            if u.path != path:
                self.send_error(404)
                return
            got.update({k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()})
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(b"Login done, you can close this tab.\n")

        def log_message(self, *a):
            pass

    srv = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    srv.timeout = 5
    redirect = f"http://127.0.0.1:{srv.server_port}{path}"
    query = urllib.parse.urlencode(
        {
            "client_id": client_id,
            "redirect_uri": redirect,
            "response_type": "code",
            "scope": scope,
            "state": state,
            "code_challenge_method": "S256",
            "code_challenge": challenge,
        }
    )
    say(
        "Open this address in the browser and log in:\n\n  "
        + auth_url
        + "?"
        + query
        + "\n"
    )
    deadline = time.monotonic() + 600
    while "state" not in got and time.monotonic() < deadline:
        srv.handle_request()
    if got.get("state") != state or "code" not in got:
        sys.exit(
            f"login failed: {got.get('error_description') or got.get('error') or 'no answer'}"
        )
    reply = fetch(
        token_url,
        urllib.parse.urlencode(
            {
                "grant_type": "authorization_code",
                "code": got["code"],
                "redirect_uri": redirect,
                "client_id": client_id,
                "code_verifier": verifier,
            }
        ).encode(),
    )
    return json.loads(reply)["access_token"]


def eduroam():
    ep = json.loads(fetch(GETEDUROAM, headers={"Accept": "application/json"}))[
        "http://letswifi.app/api#v2"
    ]
    token = oauth(
        ep["authorization_endpoint"],
        ep["token_endpoint"],
        "app.geteduroam.sh",
        "eap-metadata",
        "/",
    )
    return fetch(ep["eapconfig_endpoint"], b"", {"Authorization": "Bearer " + token})


def eap(part, text, server):
    """One part of an eap-config: the PKCS12 (binary), its passphrase or the CA chain (PEM).

    Fails unless the profile names `server` as the RADIUS server, since the
    NetworkManager profile only trusts that name.
    """
    root = ET.fromstring(text)

    def find(name):
        return [e for e in root.iter() if e.tag.rsplit("}", 1)[-1] == name]

    ids = [e.text.strip() for e in find("ServerID")]
    if not any(i == server or i.endswith("." + server) for i in ids):
        sys.exit(f"the eap-config names the RADIUS servers {ids}, not {server}")
    if part == "pass":
        return find("Passphrase")[0].text.strip().encode()
    if part == "p12":
        return base64.b64decode(find("ClientCertificate")[0].text)
    if part == "ca":
        return "".join(
            ssl.DER_cert_to_PEM_cert(base64.b64decode(e.text)) for e in find("CA")
        ).encode()
    sys.exit("unknown part " + part)


def wg_config(text, private_key, routes):
    out = []
    for line in text.splitlines():
        key = line.split("=")[0].strip()
        if (
            key == "DNS"
        ):  # the share resolves publicly; wg-quick needs resolvconf for it
            continue
        if key == "Endpoint":  # wg-quick exempts it from the tunnel only for 0.0.0.0/0
            host = line.split("=", 1)[1].rsplit(":", 1)[0].strip().strip("[]")
            try:
                addr = ipaddress.ip_address(host)
            except ValueError:
                addr = None
            if addr and any(addr in ipaddress.ip_network(r) for r in routes):
                sys.exit(
                    f"the WireGuard endpoint {host} is inside the routes; use openvpn"
                )
        out.append("AllowedIPs = " + ", ".join(routes) if key == "AllowedIPs" else line)
        if line.strip() == "[Interface]":
            out.append("PrivateKey = " + private_key)
    return "\n".join(out) + "\n"


def ovpn_config(text, routes):
    # the server pushes redirect-gateway; route-nopull and the filter drop that, the
    # grep drops one written into the profile itself
    kept = [
        line
        for line in text.splitlines()
        if not line.startswith(("redirect-gateway", "redirect-private"))
    ]
    kept += ["route-nopull", "pull-filter ignore redirect-gateway"]
    for r in routes:
        n = ipaddress.ip_network(r)
        kept.append(f"route {n.network_address} {n.netmask}")
    return "\n".join(kept) + "\n"


def vpn(base, routes, proto):
    routes = routes.split(",")
    profile = os.environ.get(
        "UNI_VPN_PROFILE", ""
    )  # default: the first, highest priority
    d = json.loads(fetch(base + ".well-known/vpn-user-portal"))["api"][
        "http://eduvpn.org/api#3"
    ]
    token = {
        "Authorization": "Bearer "
        + oauth(
            d["authorization_endpoint"],
            d["token_endpoint"],
            "org.eduvpn.app.linux",
            "config",
            "/callback",
        )
    }
    profiles = json.loads(fetch(d["api_endpoint"] + "/info", headers=token))["info"][
        "profile_list"
    ]
    say(
        "profiles: "
        + ", ".join(f"{p['profile_id']} ({p['display_name']})" for p in profiles)
    )
    chosen = [
        p
        for p in profiles
        if profile in ("", p["profile_id"])
        and any(
            x.startswith(proto)
            for x in p.get("vpn_proto_transport_list") or p.get("vpn_proto_list") or []
        )
    ]
    if not chosen:
        sys.exit(
            f"no profile{' ' + profile if profile else ''} offers {proto}; "
            "set uni-augsburg.vpn.protocol to the other one or pick UNI_VPN_PROFILE"
        )
    p = chosen[0]
    say(f"profile {p['profile_id']}: {proto}")
    form = {"profile_id": p["profile_id"]}
    if proto == "wireguard":
        key = subprocess.run(
            ["wg", "genkey"], capture_output=True, text=True, check=True
        ).stdout.strip()
        form["public_key"] = subprocess.run(
            ["wg", "pubkey"], input=key, capture_output=True, text=True, check=True
        ).stdout.strip()
    conf = fetch(
        d["api_endpoint"] + "/connect",
        urllib.parse.urlencode(form).encode(),
        {**token, "Accept": f"application/x-{proto}-profile"},
    )
    return (
        wg_config(conf, key, routes)
        if proto == "wireguard"
        else ovpn_config(conf, routes)
    )


if __name__ == "__main__":
    cmd, *args = sys.argv[1:]
    if cmd == "eduroam":
        sys.stdout.write(eduroam())
    elif cmd == "eap":
        sys.stdout.buffer.write(eap(*args[:1], sys.stdin.read(), *args[1:]))
    elif cmd == "vpn":
        sys.stdout.write(vpn(*args))
    else:
        sys.exit(__doc__)

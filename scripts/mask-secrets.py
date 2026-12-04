import json
import re
import sys
import os

def mask_secrets(project_path, device_name):
    print(f"Masking secrets for {device_name} in {project_path} ...")
    
    # 1. UCI
    uci_path = os.path.join(project_path, f"{device_name}-uci")
    if os.path.exists(uci_path):
        with open(uci_path, "r", encoding="utf-8") as f:
            uci = f.read()
        uci = re.sub(r"(wireless\.[^\r\n]+\.key=).*", r"\1'xxxxxxxxxx'", uci)
        uci = re.sub(r"(ddns\.myddns_ipv4\.password=).*", r"\1'password'\\''s changed'", uci)
        with open(uci_path, "w", encoding="utf-8", newline="\n") as f:
            f.write(uci)
        print(f"  Masked {uci_path}")

    # 2. /etc/config/wireless
    wifi_path = os.path.join(project_path, "rootfs", "etc", "config", "wireless")
    if os.path.exists(wifi_path):
        with open(wifi_path, "r", encoding="utf-8") as f:
            wifi = f.read()
        wifi = re.sub(r"(\toption key ).*", r"\1'xxxxxxxxxx'", wifi)
        with open(wifi_path, "w", encoding="utf-8", newline="\n") as f:
            f.write(wifi)
        print(f"  Masked {wifi_path}")

    # 3. /etc/config/ddns
    ddns_path = os.path.join(project_path, "rootfs", "etc", "config", "ddns")
    if os.path.exists(ddns_path):
        with open(ddns_path, "r", encoding="utf-8") as f:
            ddns = f.read()
        def repl_ddns(m):
            sec = m.group(0)
            return re.sub(r"(\toption password ).*", r"\1'password'\\''s changed'", sec)
        ddns = re.sub(r"config service 'myddns_ipv4'[\s\S]*?(?=\nconfig|\Z)", repl_ddns, ddns)
        with open(ddns_path, "w", encoding="utf-8", newline="\n") as f:
            f.write(ddns)
        print(f"  Masked {ddns_path}")

    # 4. /etc/xray/config.json
    xray_path = os.path.join(project_path, "rootfs", "etc", "xray", "config.json")
    if os.path.exists(xray_path):
        with open(xray_path, "r", encoding="utf-8") as f:
            xray_data = json.load(f)
        for out in xray_data.get("outbounds", []):
            if out.get("protocol") == "vless":
                for v in out.get("settings", {}).get("vnext", []):
                    v["address"] = "x.x.x.x"
                    for u in v.get("users", []):
                        u["id"] = "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
                rs = out.get("streamSettings", {}).get("realitySettings", {})
                if "publicKey" in rs:
                    rs["publicKey"] = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"
                if "shortId" in rs:
                    rs["shortId"] = "xxxxxxxxxxxxxxxx"
        with open(xray_path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(xray_data, f, indent=2)
            f.write("\n")
        print(f"  Masked {xray_path}")

    print("Done.")

if __name__ == '__main__':
    if len(sys.argv) < 3:
        print("Usage: python mask-secrets.py <project_path> <device_name>")
        sys.exit(1)
    mask_secrets(sys.argv[1], sys.argv[2])

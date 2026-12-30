"""Splits pool.py into a development bank and a sealed test bank.

    python3 seal.py make DEV.json SEALDIR   # once, before any rule is changed
    python3 seal.py open SALT DEV.json TEST.json   # after the final run, to check it

Which phrases land in the test bank is decided by a random salt. The salt and the
test bank stay in SEALDIR, outside the repository, and are never printed. Only
their hashes are, so that they can be checked when they are published.
"""
import hashlib, json, os, secrets, sys
import pool

DEV_SHARE = .35


def split(salt):
    dev, test = {}, {}

    def part(cat, items):
        order = sorted(items, key=lambda x: hashlib.sha256((salt + cat + json.dumps(x, ensure_ascii=False)).encode()).hexdigest())
        n = max(1, round(len(items) * DEV_SHARE))
        return order[:n], order[n:]
    for group, src in (("ent", pool.ENTITIES), ("alias", pool.ALIASES), ("say", pool.SAY)):
        dev[group], test[group] = {}, {}
        for cat, items in src.items():
            a, b = part(group + ":" + cat, items) if len(items) > 1 else (items, items)
            dev[group][cat], test[group][cat] = a, b
    dev["name"], test["name"] = "dev", "test"
    dev["seed"], test["seed"] = "dev", hashlib.sha256(("seed" + salt).encode()).hexdigest()
    return dev, test


def dump(x, path):
    b = json.dumps(x, ensure_ascii=False, indent=1).encode()
    open(path, "wb").write(b)
    return hashlib.sha256(b).hexdigest()


if __name__ == "__main__":
    if sys.argv[1] == "make":
        _, _, devp, out = sys.argv
        assert not os.path.exists(out), "already sealed"
        os.makedirs(out, mode=0o700)
        salt = secrets.token_hex(16)
        dev, test = split(salt)
        open(os.path.join(out, "salt"), "w").write(salt)
        print("dev bank  ", dump(dev, devp))
        print("test bank ", dump(test, os.path.join(out, "test.json")))
        print("salt      ", hashlib.sha256(salt.encode()).hexdigest())
        print("pool      ", hashlib.sha256(open(pool.__file__, "rb").read()).hexdigest())
    else:
        _, _, salt, devp, testp = sys.argv
        dev, test = split(salt)
        print("dev bank  ", dump(dev, devp))
        print("test bank ", dump(test, testp))
        print("salt      ", hashlib.sha256(salt.encode()).hexdigest())

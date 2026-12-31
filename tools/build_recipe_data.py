"""Builds RecipeData.lua: when each Cooking, Alchemy, Tailoring and Leatherworking recipe can be
learned and how (trainer and its fee, vendors, drops, quests, reputation, Merchant's Favor).

Recipes, learn skill, trainer fees and sources come from one place: WhatsTraining's WoW Forever
recipe tables (WhatsTraining addon by Sveng, MIT License, Copyright (c) 2019; see
THIRD_PARTY_NOTICES.md): Crafting/Recipes/Camelot/<Profession>.lua in the WhatsTraining folder.
WoW Forever's own client tables (wago.tools DB2, below) only add the vendor price of the recipe
item that teaches a recipe, which WhatsTraining doesn't list.

Download the item table as CSV from wago.tools for the Forever build you want (1.60.1.71309 here)
into a folder:
    https://wago.tools/db2/ItemSparse/csv?build=1.60.1.71309  -> ItemSparse.csv

Then:  python tools/build_recipe_data.py <csv folder> <build> <WhatsTraining folder> > RecipeData.lua

"""
import csv
import os
import re
import sys

WT_FILES = {171: "Alchemy", 165: "Leatherworking", 197: "Tailoring", 185: "Cooking"}


class LuaTable:
    """Just enough of a Lua table reader for WhatsTraining's one-line recipe entries."""
    TOKEN = re.compile(r'\s*(?:(-?\d+(?:\.\d+)?)|"((?:[^"\\]|\\.)*)"|([A-Za-z_][\w.]*)|(.))')

    def __init__(self, text):
        self.tokens = [m.groups() for m in self.TOKEN.finditer(text) if any(m.groups())]
        self.pos = 0

    def peek(self, ahead=0):
        return self.tokens[self.pos + ahead] if self.pos + ahead < len(self.tokens) else (None, None, None, None)

    def value(self):
        num, string, name, sym = self.peek()
        self.pos += 1
        if num is not None:
            return float(num) if "." in num else int(num)
        if string is not None:
            return string
        if name is not None:
            return {"true": True, "false": False, "nil": None}.get(name, name)
        if sym == "{":
            result, index = {}, 1
            while self.peek()[3] != "}":
                if self.peek()[2] is not None and self.peek(1)[3] == "=":
                    key = self.peek()[2]
                    self.pos += 2
                    result[key] = self.value()
                else:
                    result[index] = self.value()
                    index += 1
                if self.peek()[3] in (",", ";"):
                    self.pos += 1
            self.pos += 1
            return result
        raise ValueError("unexpected %r" % (sym,))


def whats_training(folder):
    recipes = {}
    for line_id, name in WT_FILES.items():
        path = os.path.join(folder, "Crafting", "Recipes", "Camelot", name + ".lua")
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line.startswith("{ spell ="):
                    entry = LuaTable(line.rstrip(",")).value()
                    entry["line"] = line_id
                    recipes[entry["spell"]] = entry
    return recipes


def listed(table):
    return [table[i] for i in sorted(k for k in table if isinstance(k, int))] if table else []


def rows(folder, name):
    with open(os.path.join(folder, name + ".csv"), encoding="utf-8", newline="") as f:
        yield from csv.DictReader(f)


def main(folder, build, wt_folder):
    wt = whats_training(wt_folder)
    wanted = {w["teach"] for w in wt.values() if w.get("teach")}
    items = {}
    for r in rows(folder, "ItemSparse"):
        item = int(r["ID"])
        if item in wanted:
            items[item] = {"price": int(r["BuyPrice"]), "name": r["Display_lang"]}

    out = []
    for spell in sorted(wt):
        w = wt[spell]
        if not w.get("skill"):
            continue
        fields = ["s=%d" % w["skill"]]
        comment = ""
        teach = w.get("teach")
        sources = listed(w.get("source"))
        if teach:
            fields.append("i=%d" % teach)
            if teach in items:
                comment = items[teach]["name"]
                if items[teach]["price"] > 0 and "vendor" in sources and not w.get("merchantFavor"):
                    fields.append("c=%d" % items[teach]["price"])
        if sources:
            fields.append('src="%s"' % ",".join(sources))
        if w.get("cost"):
            fields.append("t=%d" % w["cost"])
        if w.get("merchantFavor"):
            fields.append("m=%d" % w["merchantFavor"])
        rep = listed(w.get("reputation"))
        if rep:
            pairs = [rep[i:i + 3] for i in range(0, len(rep), 3)]
            fields.append("rep={%s}" % ",".join("%d,%d" % (p[0], p[1]) for p in pairs))
        places = []
        for v in listed(w.get("vendors")):
            place = (v.get("area"), {"Horde": "H", "Alliance": "A"}.get(v.get("faction"), ""))
            if place[0] and place not in places:
                places.append(place)
        if places:
            fields.append("v={%s}" % ",".join('{%d,"%s"}' % p for p in places))
        quests = [q for q in listed(w.get("quests")) if q.get("id")]
        if quests:
            fields.append("q={%s}" % ",".join("{%d,%d}" % (q["id"], q.get("level") or 0) for q in quests))
        out.append("    [%d] = { %s },%s" % (spell, ", ".join(fields), (" -- " + comment) if comment else ""))

    print("--[[")
    print("    BobberBuddy - Recipe data (generated by tools/build_recipe_data.py: do not edit by hand)")
    print("    From WhatsTraining's WoW Forever recipe tables; recipe item prices from the WoW Forever")
    print("    %s client tables (wago.tools DB2)." % build)
    print("    [recipe spell] = { s = skill it's learned at,")
    print("      i = recipe item that teaches it, c = that item's vendor price in copper,")
    print("      src = how it's found (trainer, vendor, drop, quest, world_object), t = trainer fee in copper,")
    print("      m = Merchant's Favor price, rep = { faction, standing (4 neutral .. 8 exalted), ... } (any one),")
    print("      v = { { zone (AreaTable ID), \"H\"/\"A\"/\"\" faction }, ... } vendors, q = { { quest, level }, ... } }")
    print()
    print("    Contains data from the WhatsTraining addon (by Sveng):")
    print("    MIT License, Copyright (c) 2019. Permission is hereby granted, free")
    print("    of charge, to any person obtaining a copy of this software and associated documentation files")
    print("    (the \"Software\"), to deal in the Software without restriction, including without limitation")
    print("    the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of")
    print("    the Software, and to permit persons to whom the Software is furnished to do so, subject to the")
    print("    following conditions: The above copyright notice and this permission notice shall be included")
    print("    in all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED \"AS IS\",")
    print("    WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED. See THIRD_PARTY_NOTICES.md.")
    print("]]")
    print()
    print("BobberBuddy = BobberBuddy or {}")
    print("BobberBuddy.RECIPE_DATA = {")
    print("\n".join(out))
    print("}")


if __name__ == "__main__":
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2], sys.argv[3])

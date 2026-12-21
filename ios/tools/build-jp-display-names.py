#!/usr/bin/env python3
"""Japanese display spellings. Never infer a kanji reading from its characters."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import re
import unicodedata

# nameRoma also contains translated phrases. Accept only spellings composed
# of Japanese morae, leaving a missing pronunciation blank.
MORAE = re.compile(r"(?:[aiueoāīūēō]|n|(?:sh|ch|ts|[kgstzdhbpmrfjwy])y?[aiueoāīūēō]|[kstp](?=[kstpc])|[ '-])+", re.I)


def reading(value):
    value = (value or "").replace("\u200b", "").strip()
    if re.search(r"\b(Station|Arena|Dome|Main|Orange|Bus|Hotel|Park|Port|Bay|Mall|Road|City|East|West|South|North)\b", value, re.I):
        return ""
    return value if MORAE.fullmatch(value) and re.search("[aiueoāīūēō]", value, re.I) else ""


def fold(value):
    return re.sub("[^a-z]", "", unicodedata.normalize("NFD", value.lower()))


def unanimous(groups):
    return {name: next(iter(values)) for name, values in groups.items()
            if name and len(values) == 1 and "" not in values}


def map_names(package, rows, east, central_ja, central_en):
    # JR East publishes independent route lists per station, in different
    # orders. Only use a unique common spelling across multiple stations.
    evidence = defaultdict(list)
    for item in east["byLineStation"].values():
        for source in item["identityEvidence"]:
            if source.get("officialEnglishRoutes"):
                evidence[item["lineId"]].append(set(source["officialEnglishRoutes"]))
    central = {r["ryokakuSenkuCd"]: r["ryokakuSenkuMei"] for r in central_en["lst"]}
    paired = {r["ryokakuSenkuMei"]: central[r["ryokakuSenkuCd"]] for r in central_ja["lst"]
              if r["ryokakuSenkuCd"] in central}
    # Osaka Metro station guide, image alt text retained in jp/osaka-en.html.
    metro = dict(zip("御堂筋線 谷町線 四つ橋線 中央線 千日前線 堺筋線 長堀鶴見緑地線 今里筋線".split(),
                     "Midosuji|Tanimachi|Yotsubashi|Chuo|Sennichimae|Sakaisuji|Nagahori Tsurumi-ryokuchi|Imazatosuji".split("|"), strict=True))
    # JR West Osaka area route map and JR Central's English rail guide.
    published = {"jp-西日本旅客鉄道-大阪環状線": "Osaka Loop Line",
                 "jp-西日本旅客鉄道-山陽新幹線": "Sanyo Shinkansen",
                 "jp-東海旅客鉄道-東海道新幹線": "Tokaido Shinkansen",
                 "jp-東日本旅客鉄道-総武線-3": "Yokosuka Line"}
    # https://www.yui-rail.co.jp/en/guide/ and
    # https://www.kotsu.metro.tokyo.jp/eng/subway_stations/
    published.update({
        "jp-沖縄都市モノレール-沖縄都市モノレール線": "Yui Rail",
        "jp-東京都-10号線新宿線": "Shinjuku Line",
        "jp-東京都-12号線大江戸線": "Oedo Line",
        "jp-東京都-12号線大江戸線-2": "Oedo Line",
        "jp-東京都-1号線浅草線": "Asakusa Line",
        "jp-東京都-6号線三田線": "Mita Line",
    })
    # JR East bilingual timetable station records and retained publisher
    # directories in station-english-sources/jp-private/{hankyu,seibu,tokyu,tobu}-*.
    for operator, pairs in {
        "東日本旅客鉄道": {"東海道線": "Tokaido", "東北線": "Tohoku", "総武線": "Sobu", "成田線-2": "Narita"},
        "阪急電鉄": {"神戸線": "Kobe", "京都線": "Kyoto", "宝塚線": "Takarazuka", "甲陽線": "Koyo",
                     "箕面線": "Minoh", "今津線": "Imazu", "今津線-2": "Imazu", "伊丹線": "Itami",
                     "嵐山線": "Arashiyama", "神戸高速線": "Kobe Kosoku"},
        "西武鉄道": {"池袋線": "Ikebukuro", "新宿線": "Shinjuku"},
        "東急電鉄": {"こどもの国線": "Kodomonokuni", "東急多摩川線": "Tokyu Tamagawa", "目黒線": "Meguro",
                     "田園都市線": "Den-en-toshi", "東横線": "Toyoko", "池上線": "Ikegami", "世田谷線": "Setagaya"},
        "東武鉄道": {"伊勢崎線": "Isesaki", "日光線": "Tobu Nikko", "東上本線": "Tobu Tojo"},
    }.items():
        for route, english in pairs.items():
            published[f"jp-{operator}-{route}"] = english + " Line"
    chinese = {"zh-Hans": defaultdict(set), "zh-Hant": defaultdict(set)}
    # Individual railpack lines. JR East's station lists use a combined
    # Tohoku/Hokkaido service caption, which spans two distinct corridors.
    published.update({"jp-東日本旅客鉄道-東北新幹線": "Tohoku Shinkansen",
                      "jp-西日本旅客鉄道-北陸新幹線": "Hokuriku Shinkansen"})
    by_id, by_line, by_station = {}, defaultdict(set), defaultdict(set)
    # Published JR East route names present in the map but without their own
    # N02 line ID in the physical package.
    by_line["秋田新幹線"].add("Akita Shinkansen")
    by_line["山形新幹線"].add("Yamagata Shinkansen")
    official = defaultdict(set)
    # Operator-specific Japanese readings, including the Kobe homonym.
    readings = {"jp-西日本旅客鉄道-山陰線": "San'in Line", "jp-西日本旅客鉄道-山陰線-2": "San'in Line",
                "jp-神戸市-山手線": "Yamate Line", "jp-東京地下鉄-7号線南北線": "Nanboku Line"}
    for line in package["lines"]:
        key, name = line["id"], line["name"]
        label = line.get("nameNorm") or name
        value = published.get(key)
        if key.startswith("jp-東海旅客鉄道-") and name in paired:
            value = paired[name]
        if key.startswith("jp-大阪市高速電気軌道-") and label in metro:
            value = metro[label] + " Line"
        if not value and len(evidence[key]) >= 2:
            common = set.intersection(*evidence[key])
            if len(common) == 1:
                candidate = next(iter(common))
                if ("新幹線" in name) == ("Shinkansen" in candidate):
                    value = candidate
        if not value:
            value = readings.get(key)
        if not value:
            roman = line.get("nameRoma", "").replace("’", "'")
            if label.endswith("線") and roman.endswith(" Line"):
                stem = reading(roman[:-5].removesuffix(" Main").replace("Orange", "Orenji"))
                value = stem + (" Main Line" if label.endswith("本線") else " Line") if stem else ""
            else:
                value = reading(roman)
        if value:
            # Apply the English display convention before resolving name-only aliases.
            value = re.sub(r"[- ]honsen$", " Main Line", value, flags=re.I)
            value = re.sub(r"[- ]sen$| line$", " Line", value, flags=re.I)
            if key.startswith("jp-万葉線-"):
                value = value.replace("Man'yosen ", "Manyo ")
            by_id[key] = value
        for native in (name, label):
            by_line[native].add(value)
        for group, native, *_ in line["stations"]:
            row = rows[key + ":" + group]
            by_station[native].add(row["en"] or row["romaji"])
            for tag, names in chinese.items():
                names[native].add(row[tag.replace("-", "_")])
            if row["en"]:
                official[native].add(row["en"])
    for native, values in official.items():
        if len(values) == 1 and all(fold(v) == fold(next(iter(values))) for v in by_station[native]):
            by_station[native] = values
    return dict(lines=by_id, lineNames=unanimous(by_line), stations=unanimous(by_station),
                localizedStations={tag: unanimous(names) for tag, names in chinese.items()})


def main():
    ios = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-data", type=Path, required=True,
                        help="Directory containing the verified JR East and JR Central archives")
    parser.add_argument("--output", type=Path,
                        default=ios / "RailKit/Sources/RailCore/Resources/jp-display-names.json")
    args = parser.parse_args()

    def read(path):
        return json.loads(path.read_text(encoding="utf-8"))

    central = args.source_data / "station-english-sources/jp"
    labels = map_names(
        read(ios.parent / "app/public/rail/jp-2025.json"),
        read(ios / "Resources/jp-station-names.json")["byCode"],
        read(args.source_data / "station-english-verified-jp-east.json"),
        read(central / "central-ja.json"),
        read(central / "central-en.json"),
    )
    args.output.write_text(json.dumps(labels, ensure_ascii=False, sort_keys=True, indent=2) + "\n",
                           encoding="utf-8")


if __name__ == "__main__":
    main()

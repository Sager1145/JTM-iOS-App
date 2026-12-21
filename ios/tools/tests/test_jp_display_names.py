import json
from pathlib import Path
import runpy
import unittest


IOS = Path(__file__).resolve().parents[2]
map_names = runpy.run_path(str(IOS / "tools/build-jp-display-names.py"))["map_names"]


class JapaneseDisplayNamesTests(unittest.TestCase):
    def test_english_line_suffixes_and_shared_alias(self):
        lines = [
            {"id": key, "name": name, "nameRoma": roman, "stations": []}
            for key, name, roman in [
                ("a", "東海道線", "Tokaido Line"),
                ("jp-東日本旅客鉄道-東海道線", "東海道線", ""),
                ("b", "京阪本線", "Keihan Main Line"),
                ("jp-神戸市-山手線", "山手線", ""),
                ("jp-東海旅客鉄道-東海道新幹線", "東海道新幹線", ""),
            ]
        ]
        labels = map_names({"lines": lines}, {}, {"byLineStation": {}}, {"lst": []}, {"lst": []})
        self.assertEqual(labels["lines"]["a"], "Tokaido Line")
        self.assertEqual(labels["lineNames"]["東海道線"], "Tokaido Line")
        self.assertEqual(labels["lineNames"]["京阪本線"], "Keihan Main Line")
        self.assertEqual(labels["lineNames"]["山手線"], "Yamate Line")
        self.assertEqual(labels["lineNames"]["東海道新幹線"], "Tokaido Shinkansen")

    def test_yamate_and_yamanote_require_operator_ids(self):
        package = {"lines": [
            {"id": "jp-神戸市-山手線", "name": "山手線", "stations": []},
            {"id": "jp-東日本旅客鉄道-山手線", "name": "山手線", "nameRoma": "Yamanote Line", "stations": []},
        ]}
        labels = map_names(package, {}, {"byLineStation": {}}, {"lst": []}, {"lst": []})
        self.assertEqual(labels["lines"]["jp-神戸市-山手線"], "Yamate Line")
        self.assertEqual(labels["lines"]["jp-東日本旅客鉄道-山手線"], "Yamanote Line")
        self.assertNotIn("山手線", labels["lineNames"])

    def test_native_station_names_and_ambiguous_aliases(self):
        resource = IOS / "RailKit/Sources/RailCore/Resources/jp-display-names.json"
        labels = json.loads(resource.read_text(encoding="utf-8"))
        self.assertEqual(labels["stations"]["福大前"], "Fukuoka University")
        self.assertEqual(labels["stations"]["大村車両基地"], "Ōmura-Sharyō-Kichi")
        self.assertEqual(labels["stations"]["那覇空港"], "Naha Airport")
        self.assertEqual(labels["localizedStations"]["zh-Hans"]["那覇空港"], "那霸机场")
        self.assertEqual(labels["localizedStations"]["zh-Hant"]["那覇空港"], "那覇機場")
        self.assertNotIn("上道", labels["stations"])

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/display/display_id.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/persisted_display_choice.dart';

DisplayInfo _d({
  required String id,
  String? name,
  double width = 1920,
  double height = 1080,
  double originX = 0,
  double originY = 0,
  bool primary = false,
  Offset? position,
}) {
  return DisplayInfo(
    id: DisplayId(id),
    osName: name,
    size: Size(width, height),
    position: position,
    workAreaOrigin: Offset(originX, originY),
    workAreaSize: Size(width, height),
    scaleFactor: 1.0,
    isPrimary: primary,
  );
}

void main() {
  group('PersistedDisplayChoice.fromDisplay', () {
    test('captures osName, size, and position', () {
      final d = _d(id: 'a', name: 'Dell U2723QE', originX: 1920);
      final choice = PersistedDisplayChoice.fromDisplay(d);
      expect(choice.osName, 'Dell U2723QE');
      expect(choice.widthLogical, 1920);
      expect(choice.heightLogical, 1080);
      expect(choice.xOffsetLogical, 1920);
      expect(choice.yOffsetLogical, 0);
    });

    test('null osName becomes empty string', () {
      final d = _d(id: 'a', name: null);
      final choice = PersistedDisplayChoice.fromDisplay(d);
      expect(choice.osName, '');
    });
  });

  group('PersistedDisplayChoice.matchIn — exact', () {
    test('all fields match → exact', () {
      final d = _d(id: 'a', name: 'Dell U2723QE', originX: 1920);
      final choice = PersistedDisplayChoice.fromDisplay(d);
      final match = choice.matchIn([d])!;
      expect(match.display, d);
      expect(match.strength, PersistedDisplayChoiceMatchStrength.exact);
    });
  });

  group('PersistedDisplayChoice.matchIn — strong', () {
    test('same name+size, different position → strong', () {
      final original = _d(id: 'a', name: 'Dell U2723QE', originX: 1920);
      final moved = _d(id: 'a', name: 'Dell U2723QE', originX: 3840);
      final choice = PersistedDisplayChoice.fromDisplay(original);
      final match = choice.matchIn([moved])!;
      expect(match.display, moved);
      expect(match.strength, PersistedDisplayChoiceMatchStrength.strong);
    });

    test('exact wins over strong when both available', () {
      final exact = _d(id: 'a', name: 'Dell U2723QE', originX: 1920);
      final strong = _d(id: 'b', name: 'Dell U2723QE', originX: 3840);
      final choice = PersistedDisplayChoice.fromDisplay(exact);
      final match = choice.matchIn([strong, exact])!;
      expect(match.display, exact);
      expect(match.strength, PersistedDisplayChoiceMatchStrength.exact);
    });
  });

  group('PersistedDisplayChoice.matchIn — weak', () {
    test('same name, different size → weak', () {
      final original =
          _d(id: 'a', name: 'Dell U2723QE', width: 3840, height: 2160);
      final different =
          _d(id: 'a', name: 'Dell U2723QE', width: 1920, height: 1080);
      final choice = PersistedDisplayChoice.fromDisplay(original);
      final match = choice.matchIn([different])!;
      expect(match.display, different);
      expect(match.strength, PersistedDisplayChoiceMatchStrength.weak);
    });

    test('strong wins over weak when both available', () {
      final strong = _d(id: 'a', name: 'X', width: 1920, originX: 3840);
      final weak = _d(id: 'b', name: 'X', width: 1280, originX: 0);
      final origin = _d(id: 'orig', name: 'X', width: 1920);
      final choice = PersistedDisplayChoice.fromDisplay(origin);
      final match = choice.matchIn([weak, strong])!;
      expect(match.strength, PersistedDisplayChoiceMatchStrength.strong);
      expect(match.display, strong);
    });
  });

  group('PersistedDisplayChoice.matchIn — no match', () {
    test('different name AND different size → null', () {
      final origin = _d(id: 'orig', name: 'Dell U2723QE');
      final unrelated =
          _d(id: 'x', name: 'ASUS PA32UCX', width: 1280, height: 720);
      final choice = PersistedDisplayChoice.fromDisplay(origin);
      expect(choice.matchIn([unrelated]), isNull);
    });

    test('empty available list → null', () {
      final origin = _d(id: 'orig', name: 'Dell U2723QE');
      final choice = PersistedDisplayChoice.fromDisplay(origin);
      expect(choice.matchIn(const []), isNull);
    });
  });

  group('F-34 fingerprint v2', () {
    test(
        'fromDisplay stores the clean monitor origin, not the polluted '
        'work-area origin, and is version 2', () {
      final d = _d(
        id: 'a',
        name: 'DP-3',
        originX: 1728,
        originY: 151,
        position: const Offset(1728, 0),
      );
      final c = PersistedDisplayChoice.fromDisplay(d);
      expect(c.xOffsetLogical, 1728);
      expect(c.yOffsetLogical, 0);
      expect(c.version, 2);
      expect(c.toJson()['version'], 2);
    });

    test('JSON without version is legacy v1; with version 2 roundtrips', () {
      final v1 = PersistedDisplayChoice.fromJson({
        'osName': 'DP-3',
        'widthLogical': 1920.0,
        'heightLogical': 1080.0,
        'xOffsetLogical': 1728.0,
        'yOffsetLogical': 151.0,
      });
      expect(v1.version, 1);
      final v2 = PersistedDisplayChoice.fromJson(v1.toJson());
      expect(v2.version, v1.version, reason: 'a v1 stays v1 until healed');

      final fresh = PersistedDisplayChoice.fromDisplay(_d(id: 'a', name: 'X'));
      expect(PersistedDisplayChoice.fromJson(fresh.toJson()), fresh);
      expect(PersistedDisplayChoice.fromJson(fresh.toJson()).version, 2);
    });

    test('legacy v1 (1728,151) still matches DP-3 at (1728,0): x only → exact',
        () {
      const legacy = PersistedDisplayChoice(
        osName: 'DP-3',
        widthLogical: 1920,
        heightLogical: 1080,
        xOffsetLogical: 1728,
        yOffsetLogical: 151,
        version: 1,
      );
      final dp3 = _d(
        id: 'a',
        name: 'DP-3',
        originX: 1728,
        originY: 35,
        position: const Offset(1728, 0),
      );
      final m = legacy.matchIn([dp3])!;
      expect(m.display, dp3);
      expect(m.strength, PersistedDisplayChoiceMatchStrength.exact);
    });

    test('v2 compares y as well: same name+size, y differs → strong', () {
      final saved = PersistedDisplayChoice.fromDisplay(
          _d(id: 'a', name: 'DP-3', position: const Offset(1728, 0)));
      final moved =
          _d(id: 'a', name: 'DP-3', position: const Offset(1728, 500));
      expect(saved.matchIn([moved])!.strength,
          PersistedDisplayChoiceMatchStrength.strong);
    });

    test('position tolerance is 2 px on each compared axis', () {
      final saved = PersistedDisplayChoice.fromDisplay(
          _d(id: 'a', name: 'DP-3', position: const Offset(100, 0)));
      final near = _d(id: 'a', name: 'DP-3', position: const Offset(102, 2));
      final far = _d(id: 'a', name: 'DP-3', position: const Offset(103, 0));
      expect(saved.matchIn([near])!.strength,
          PersistedDisplayChoiceMatchStrength.exact);
      expect(saved.matchIn([far])!.strength,
          PersistedDisplayChoiceMatchStrength.strong);
    });
  });

  group('F-34 geometry tier (connector renames, Trin 16-20, 22)', () {
    PersistedDisplayChoice saved(String name, {Offset pos = Offset.zero}) =>
        PersistedDisplayChoice.fromDisplay(
            _d(id: 'x', name: name, position: pos));

    test('renamed connector, unique same-size display → geometry', () {
      final dp3 = _d(id: 'a', name: 'DP-3', position: const Offset(1728, 0));
      final m = saved('DP-1', pos: const Offset(1728, 0)).matchIn([dp3])!;
      expect(m.display, dp3);
      expect(m.strength, PersistedDisplayChoiceMatchStrength.geometry);
    });

    test('geometry works even when the position also moved', () {
      final dp3 = _d(id: 'a', name: 'DP-3', position: const Offset(0, 0));
      final m = saved('DP-1', pos: const Offset(1728, 0)).matchIn([dp3])!;
      expect(m.strength, PersistedDisplayChoiceMatchStrength.geometry);
    });

    test('ambiguous same-size candidates, no unique position → null (Trin 18)',
        () {
      final a = _d(id: 'a', name: 'DP-3', position: const Offset(0, 0));
      final b = _d(id: 'b', name: 'HDMI-1', position: const Offset(1920, 0));
      expect(saved('DP-1', pos: const Offset(5000, 0)).matchIn([a, b]), isNull);
    });

    test(
        'ambiguous candidates but exactly one at the saved position → '
        'geometry', () {
      final a = _d(id: 'a', name: 'DP-3', position: const Offset(0, 0));
      final b = _d(id: 'b', name: 'HDMI-1', position: const Offset(1920, 0));
      final m = saved('DP-1', pos: const Offset(1920, 0)).matchIn([a, b])!;
      expect(m.display, b);
      expect(m.strength, PersistedDisplayChoiceMatchStrength.geometry);
    });

    test('geometry beats weak when connectors swap names (Trin 17)', () {
      // Saved: DP-1, 1920x1080. After replug the name DP-1 now belongs to a
      // smaller monitor; our monitor came back as DP-3.
      final sameName = _d(
          id: 'a',
          name: 'DP-1',
          width: 1280,
          height: 720,
          position: const Offset(0, 0));
      final ours = _d(id: 'b', name: 'DP-3', position: const Offset(1280, 0));
      final m =
          saved('DP-1', pos: const Offset(1280, 0)).matchIn([sameName, ours])!;
      expect(m.display, ours);
      expect(m.strength, PersistedDisplayChoiceMatchStrength.geometry);
    });

    test('weak still applies when no same-size candidate exists', () {
      final sameName = _d(id: 'a', name: 'DP-1', width: 1280, height: 720);
      final m = saved('DP-1').matchIn([sameName])!;
      expect(m.strength, PersistedDisplayChoiceMatchStrength.weak);
    });

    test('ambiguous geometry falls through to a weak name match', () {
      final weak = _d(id: 'w', name: 'DP-1', width: 1280, height: 720);
      final a = _d(id: 'a', name: 'DP-3', position: const Offset(0, 0));
      final b = _d(id: 'b', name: 'DP-4', position: const Offset(1920, 0));
      final m =
          saved('DP-1', pos: const Offset(9999, 0)).matchIn([a, b, weak])!;
      expect(m.display, weak);
      expect(m.strength, PersistedDisplayChoiceMatchStrength.weak);
    });

    test('legacy empty name vs a named display resolves by geometry', () {
      final dp3 = _d(id: 'a', name: 'DP-3', position: const Offset(0, 0));
      final m = saved('').matchIn([dp3])!;
      expect(m.display, dp3);
      expect(m.strength, PersistedDisplayChoiceMatchStrength.geometry);
    });

    test("empty, null and 'Unknown' names equal each other (pinned)", () {
      for (final other in <String?>['', null, 'Unknown', '  Unknown ']) {
        final d = _d(id: 'a', name: other, position: Offset.zero);
        final m = saved('').matchIn([d])!;
        expect(m.strength, PersistedDisplayChoiceMatchStrength.exact,
            reason: "'' should equal ${other == null ? 'null' : "'$other'"}");
      }
      final m = saved('Unknown')
          .matchIn([_d(id: 'a', name: null, position: Offset.zero)])!;
      expect(m.strength, PersistedDisplayChoiceMatchStrength.exact);
    });

    test('name comparison trims whitespace', () {
      final d = _d(id: 'a', name: ' DP-3 ', position: Offset.zero);
      expect(saved('DP-3').matchIn([d])!.strength,
          PersistedDisplayChoiceMatchStrength.exact);
    });

    test('real model name saved + different-name same-size monitor → null', () {
      final asus =
          _d(id: 'b', name: 'ASUS PA32UCX', position: const Offset(0, 0));
      expect(saved('Dell U2723QE').matchIn([asus]), isNull);
    });

    test('geometry needs BOTH names unstable (connector vs model → null)', () {
      final model =
          _d(id: 'b', name: 'Dell U2723QE', position: const Offset(0, 0));
      final conn = _d(id: 'c', name: 'DP-3', position: const Offset(0, 0));
      expect(saved('DP-1').matchIn([model]), isNull,
          reason: 'candidate has a real model name');
      expect(saved('Dell U2723QE').matchIn([conn]), isNull,
          reason: 'saved name is a real model name');
    });

    test('Windows device-path names count as unstable', () {
      final d =
          _d(id: 'a', name: r'\\.\DISPLAY2', position: const Offset(0, 0));
      expect(saved(r'\\.\DISPLAY1').matchIn([d])!.strength,
          PersistedDisplayChoiceMatchStrength.geometry);
    });

    test(
        'resolution change on the chosen display with another same-size '
        'monitor present → weak, not geometry', () {
      // Saved: DP-1 1920x1080 at x=0. DP-1 is now 1280x720; DP-2 happens to
      // be 1920x1080 at x=1920 (uncorroborated).
      final chosenNow = _d(
          id: 'a',
          name: 'DP-1',
          width: 1280,
          height: 720,
          position: const Offset(0, 0));
      final other = _d(id: 'b', name: 'DP-2', position: const Offset(1920, 0));
      final m = saved('DP-1').matchIn([other, chosenNow])!;
      expect(m.display, chosenNow);
      expect(m.strength, PersistedDisplayChoiceMatchStrength.weak);
    });

    test('exact still beats geometry candidates', () {
      final other = _d(id: 'o', name: 'DP-9', position: const Offset(0, 0));
      final mine = _d(id: 'm', name: 'DP-1', position: const Offset(0, 0));
      final m = saved('DP-1').matchIn([other, mine])!;
      expect(m.display, mine);
      expect(m.strength, PersistedDisplayChoiceMatchStrength.exact);
    });
  });

  group('PersistedDisplayChoice JSON', () {
    test('toJson + fromJson roundtrip', () {
      const original = PersistedDisplayChoice(
        osName: 'Dell U2723QE',
        widthLogical: 3840,
        heightLogical: 2160,
        xOffsetLogical: 1920,
        yOffsetLogical: 100,
      );
      final restored = PersistedDisplayChoice.fromJson(original.toJson());
      expect(restored, original);
    });

    test('fromJson missing fields → safe defaults', () {
      final restored = PersistedDisplayChoice.fromJson({});
      expect(restored.osName, '');
      expect(restored.widthLogical, 0);
      expect(restored.heightLogical, 0);
      expect(restored.xOffsetLogical, 0);
      expect(restored.yOffsetLogical, 0);
    });
  });

  group('PersistedDisplayChoice equality', () {
    test('same fields → equal + same hash', () {
      const a = PersistedDisplayChoice(
        osName: 'X',
        widthLogical: 1920,
        heightLogical: 1080,
        xOffsetLogical: 0,
        yOffsetLogical: 0,
      );
      const b = PersistedDisplayChoice(
        osName: 'X',
        widthLogical: 1920,
        heightLogical: 1080,
        xOffsetLogical: 0,
        yOffsetLogical: 0,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('different name → not equal', () {
      const a = PersistedDisplayChoice(
        osName: 'X',
        widthLogical: 1920,
        heightLogical: 1080,
        xOffsetLogical: 0,
        yOffsetLogical: 0,
      );
      const b = PersistedDisplayChoice(
        osName: 'Y',
        widthLogical: 1920,
        heightLogical: 1080,
        xOffsetLogical: 0,
        yOffsetLogical: 0,
      );
      expect(a, isNot(b));
    });
  });
}

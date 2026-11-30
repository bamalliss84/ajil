import 'package:ajil_core/ajil_core.dart';
import 'package:test/test.dart';

void main() {
  test('الحدود الافتراضية تطابق app.plans (migration 17)', () {
    final m = {for (final p in PlanCatalog.plans) p.code: [p.branches, p.users, p.devices]};
    expect(m, {
      'local': [1, 1, 1],
      'cloud': [1, 2, 2],
      'business': [3, 5, 5],
      'enterprise': [null, null, null],
    });
    expect(PlanCatalog.plans.where((p) => !p.isCloud).map((p) => p.code), ['local']);
  });

  test('لا أسعار في دليل الباقات', () {
    for (final p in PlanCatalog.plans) {
      for (final t in [p.tagline, ...p.features]) {
        expect(t, isNot(matches(RegExp(r'ريال|ر\.س|سعر|\$|SAR|YER|[0-9٠-٩]+\s*(ر|ريال)'))), reason: t);
      }
    }
  });

  test('حدود الخادم تُعتمد والمميزات تبقى', () {
    final l = PlanCatalog.withServerLimits([
      {'code': 'cloud', 'name_ar': 'سحابة', 'branches_included': 2, 'users_limit': 3, 'devices_limit': 4},
      {'code': 'enterprise', 'name_ar': 'مؤسسات', 'branches_included': null, 'users_limit': null, 'devices_limit': null},
    ]);
    final cloud = l.firstWhere((p) => p.code == 'cloud');
    expect([cloud.branches, cloud.users, cloud.devices], [2, 3, 4]);
    expect(cloud.features, PlanCatalog.of('cloud')!.features);
    expect(l.firstWhere((p) => p.code == 'business').users, 5); // غير موجودة في الصفوف ← الافتراضي
  });

  test('البقالة السحابية لا تُعرض عليها المحلية', () {
    expect(PlanCatalog.offeredFor('cloud', isCloudStore: true).map((p) => p.code), ['cloud', 'business', 'enterprise']);
    expect(PlanCatalog.offeredFor('trial', isCloudStore: false).length, 4);
  });

  test('صياغة الأعداد', () {
    final b = PlanCatalog.of('business')!;
    expect([b.branchesLabel, b.usersLabel, b.devicesLabel], ['3 فروع', '5 مستخدمين', '5 أجهزة']);
    final c = PlanCatalog.of('cloud')!;
    expect([c.branchesLabel, c.usersLabel, c.devicesLabel], ['فرع واحد', 'مستخدمان', 'جهازان']);
    expect(PlanCatalog.of('enterprise')!.branchesLabel, 'فروع بلا حد');
  });
}

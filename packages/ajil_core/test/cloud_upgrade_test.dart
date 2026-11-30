import 'package:ajil_core/ajil_core.dart';
import 'package:decimal/decimal.dart';
import 'package:test/test.dart';

LedgerTx tx(String id, String device, int seq, DateTime at, {String? voids, int? serverSeq}) => LedgerTx(
      id: id,
      storeId: 's',
      branchId: 'b',
      customerId: 'c',
      kind: voids == null ? TxKind.debt : TxKind.voided,
      amount: Decimal.fromInt(10),
      currency: 'YER',
      voidedId: voids,
      createdBy: 'u',
      deviceId: device,
      deviceSeq: seq,
      createdAt: at,
      serverSeq: serverSeq,
    );

void main() {
  final d0 = DateTime(2026, 11, 1);
  DateTime day(int n) => d0.add(Duration(days: n));

  test('جهاز واحد: ترتيب الكتابة (device_seq) حتى مع تغيير التاريخ للوراء', () {
    final order = CloudUpgrade.uploadOrder([
      tx('c', 'A', 3, day(5)),
      tx('a', 'A', 1, day(2)),
      tx('b', 'A', 2, day(-20)), // سداد بتاريخ قديم كُتب بعد الأولى
    ]);
    expect(order, ['a', 'b', 'c']);
  });

  test('جهاز سابق (قبل النقل) أولاً، ثم هذا الجهاز', () {
    final order = CloudUpgrade.uploadOrder([
      tx('n1', 'NEW', 1, day(10)),
      tx('o2', 'OLD', 2, day(4)),
      tx('n2', 'NEW', 2, day(-30)), // تاريخ قديم في الجهاز الجديد لا يقدّمه
      tx('o1', 'OLD', 1, day(3)),
    ]);
    expect(order, ['o1', 'o2', 'n1', 'n2']);
  });

  test('المرفوع سابقاً (له server_seq) لا يُعاد', () {
    expect(CloudUpgrade.uploadOrder([tx('x', 'A', 1, day(1), serverSeq: 7), tx('y', 'A', 2, day(2))]), ['y']);
  });

  test('الإلغاء بعد أصله دائماً', () {
    final order = CloudUpgrade.uploadOrder([
      tx('v', 'OLD', 1, day(1), voids: 'n1'), // ساعة الجهاز القديم متأخرة
      tx('n1', 'NEW', 1, day(5)),
      tx('n2', 'NEW', 2, day(6)),
    ]);
    expect(order.indexOf('v'), greaterThan(order.indexOf('n1')));
    expect(order.toSet(), {'v', 'n1', 'n2'});
  });
}

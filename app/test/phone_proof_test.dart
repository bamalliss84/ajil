import 'package:ajil/data/remote/remote_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('إثبات واتساب يُرسل الطلب والسر بدل الرمز', () {
    expect(const PhoneProof.whatsapp('r1', 's1').toBody(), {'wa_request': 'r1', 'wa_secret': 's1'});
    expect(const PhoneProof.whatsapp('r1', 's1').toBody(otpField: 'otp'), {'wa_request': 'r1', 'wa_secret': 's1'});
  });

  test('رمز SMS في حقل الدالة', () {
    expect(const PhoneProof.otp('123456').toBody(), {'code': '123456'});
    expect(const PhoneProof.otp('123456').toBody(otpField: 'otp'), {'otp': '123456'});
  });
}

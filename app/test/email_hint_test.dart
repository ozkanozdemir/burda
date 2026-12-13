import 'package:burda/email_hint.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('üniversite adresinde son harf hatası', () {
    expect(emailSuggestion('001@ogr.dpu.edu.te'), '001@ogr.dpu.edu.tr');
    expect(emailSuggestion('test@ogr.dpu.edu.te'), 'test@ogr.dpu.edu.tr');
    expect(emailSuggestion(' Ad.Soyad@dpu.edu.t '), 'ad.soyad@dpu.edu.tr');
  });

  test('doğru adreslere öneri yok', () {
    expect(emailSuggestion('001@ogr.dpu.edu.tr'), isNull);
    expect(emailSuggestion('ozkan@gmail.com'), isNull);
    expect(emailSuggestion('ali@firma.com.tr'), isNull);
    expect(
      emailSuggestion('ali@bsu.edu.az'),
      isNull,
    ); // iki harf farkı: gerçek bir ülke
  });

  test('yaygın sağlayıcılarda yazım hatası', () {
    expect(emailSuggestion('ali@gmial.com'), 'ali@gmail.com');
    expect(emailSuggestion('ali@hotmial.com'), 'ali@hotmail.com');
    expect(emailSuggestion('ali@gmail.co'), 'ali@gmail.com');
  });

  test('eksik ya da bozuk adres', () {
    expect(emailSuggestion(''), isNull);
    expect(emailSuggestion('ali'), isNull);
    expect(emailSuggestion('ali@'), isNull);
    expect(emailSuggestion('@gmail.co'), isNull);
  });
}

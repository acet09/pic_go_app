// 명세서 보관함 (12/12) 자동 테스트
// 입고 확정하면 입고 기록에 품목·수량·금액 + 명세서 사진 칸이 남고, 입고 탭 첫 화면 [지난 명세서] · 거래처 수정 [이 거래처 명세서]에서 봄
// 실행: flutter test test/invoice_archive_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_picgo/main.dart';
import 'package:app_picgo/screens/invoice_archive_screen.dart';
import 'package:app_picgo/screens/settings_screen.dart';
import 'package:app_picgo/services/auth_service.dart';
import 'package:app_picgo/services/invoice_ocr.dart';
import 'package:app_picgo/services/photo_store.dart';
import 'package:app_picgo/state/app_state.dart';

const store = '픽고 샐러드키친';

AppState storeState() => AppState()
  ..setMarketRows([])
  ..setMember(const Member(memberId: 'm1', userId: 'pick', email: '', phone: '', storeName: store));

InvoiceOcrResult invoice(List<OcrItem> items, {String supplier = '(주)한빛식자재', String number = 'NO-1'}) =>
    InvoiceOcrResult(lineCount: 10, supplier: supplier, recipient: store, number: number, date: '2026-12-11', items: items, rawText: '');

/// 한빛식자재 명세서 한 장 입고 (토마토 1박스 = 5kg 덜 옴)
Future<AppState> oneIntake({bool photo = true}) async {
  final s = storeState();
  await s.startIntakeFromOcr(invoice([
    OcrItem(name: '토마토', qty: 2, unit: '박스', spec: '5kg', price: 20000, amount: 40000),
    OcrItem(name: '바질', qty: 1, unit: '팩', spec: '100g', price: 3000, amount: 3000),
    OcrItem(name: '레몬 덤', qty: 1, unit: '개', spec: '', price: 0, amount: 0),
  ]));
  if (photo) s.photos = {...s.photos, 'invoice': 'C:/no/such/invoice.jpg'};
  s.setLineAmount(0, 5); // 12/12: 받은 양은 재고 단위(kg)로
  expect(s.approveIntake(), contains('입고 승인 완료'));
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('명세서 보관함 (앱 상태)', () {
    test('입고 확정: 입고 기록에 품목·받은 수량·금액(덤 제외)과 명세서 사진 칸이 남음', () async {
      final s = await oneIntake();
      final r = s.intakes.first;
      expect(r.supplier, '한빛식자재');
      expect(r.items, ['토마토 5kg', '바질 100g', '레몬 덤 1개']);
      expect(r.shortages, ['토마토 5kg 부족']);
      expect(r.amount, 43000);
      expect(r.mismatchCount, 1);
      expect(AppState.archiveSlot(r), 'archive_${r.time.millisecondsSinceEpoch}');
      expect(s.archivePhoto(r), 'C:/no/such/invoice.jpg');
      // 새 입고를 시작해도 보관한 사진은 그대로
      s.startNewIntake();
      expect(s.photos['invoice'], isNull);
      expect(s.archivePhoto(r), 'C:/no/such/invoice.jpg');
    });

    test('사진 없이 입고하면 보관함 사진도 없음', () async {
      final s = await oneIntake(photo: false);
      expect(s.archivePhoto(s.intakes.first), isNull);
    });

    test('거래처 이름은 (주)·띄어쓰기 차이를 무시하고 셈', () async {
      final s = await oneIntake();
      expect(supplierInvoiceCount(s, '한빛식자재'), 1);
      expect(supplierInvoiceCount(s, '(주) 한빛 식자재'), 1);
      expect(supplierInvoiceCount(s, '새벽농산'), 0);
    });
  });

  group('명세서 보관함 (화면)', () {
    Future<void> frames(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    void bigView(WidgetTester tester) {
      tester.view.physicalSize = const Size(1080, 3000);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
    }

    testWidgets('입고 탭 첫 화면 [지난 명세서 1장] → 보관함 → 한 장 누르면 품목·수량', (tester) async {
      bigView(tester);
      final s = await oneIntake(photo: false);
      s.startNewIntake();
      await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: MainShell())));
      await frames(tester);
      expect(find.text('지난 명세서 1장'), findsOneWidget);
      await tester.ensureVisible(find.text('전체 보기'));
      await tester.tap(find.text('전체 보기'));
      await frames(tester);

      expect(find.text('명세서 보관함'), findsOneWidget);
      expect(find.text('12월'), findsOneWidget);
      expect(find.text('12/11 · 품목 3개 · 43,000원'), findsOneWidget);
      expect(find.text('불일치 1개'), findsOneWidget);
      await tester.tap(find.text('12/11 · 품목 3개 · 43,000원'));
      await frames(tester);
      expect(find.text('토마토 5kg'), findsOneWidget);
      expect(find.text('바질 100g'), findsOneWidget);
      expect(find.text('NO-1'), findsOneWidget);
      expect(find.textContaining('사진이 없어요'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('거래처 수정 [이 거래처 명세서 1장] → 보관함이 그 거래처로 걸러져 열림', (tester) async {
      bigView(tester);
      final s = await oneIntake(photo: false);
      final sup = s.suppliers.single;
      await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(home: SupplierEditScreen(supplierId: sup.id))));
      await frames(tester);
      await tester.ensureVisible(find.text('이 거래처 명세서 1장'));
      await tester.tap(find.text('이 거래처 명세서 1장'));
      await frames(tester);
      expect(find.text('명세서 보관함'), findsOneWidget);
      expect(find.text('한빛식자재'), findsNWidgets(2)); // 거래처 칩 + 목록 한 줄
      expect(find.text('12/11 · 품목 3개 · 43,000원'), findsOneWidget);
      await tester.tap(find.text('전체'));
      await frames(tester);
      expect(find.text('12/11 · 품목 3개 · 43,000원'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('시연 데이터 명세서 보관함 견본 사진 (12/13)', () {
    late Directory docs;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    setUp(() {
      docs = Directory.systemTemp.createTempSync('picgo_docs_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) async => docs.path);
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      docs.deleteSync(recursive: true);
    });

    test('견본 이미지는 거래처별로 한 번씩만 풀고, 여러 칸이 같은 파일을 가리킴', () async {
      final linked = await PhotoStore.linkAssets({
        'archive_1': AppState.demoArchiveHanbit,
        'archive_2': AppState.demoArchiveHanbit,
        'archive_3': AppState.demoArchiveDaon,
      });
      expect(linked.length, 3);
      expect(linked['archive_1'], linked['archive_2']);
      expect(linked['archive_3'], isNot(linked['archive_1']));
      expect(linked.values.toSet().every((f) => File(f).lengthSync() > 10000), isTrue);
      expect(await PhotoStore.loadAll(), linked); // 앱을 다시 켜도 남음
      await PhotoStore.clearAll();
      expect(linked.values.any((f) => File(f).existsSync()), isFalse); // 데이터 초기화 때 함께 지워짐
    });

    test('시연 데이터를 불러오면 지난 입고마다 그 거래처 견본 사진', () async {
      final s = AppState()
        ..loadDemo()
        ..setMarketRows([]);
      for (var i = 0; i < 100 && s.photos.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(s.intakes, isNotEmpty);
      final han = s.intakes.firstWhere((r) => r.supplier == '한빛식자재');
      final dao = s.intakes.firstWhere((r) => r.supplier == '다온축산');
      expect(s.archivePhoto(han), contains('demo_archive_hanbit_'));
      expect(s.archivePhoto(dao), contains('demo_archive_daon_'));
      expect(s.intakes.every((r) => s.archivePhoto(r) != null), isTrue);
      expect(s.photos['invoice'], isNull); // 지금 진행 중인 입고 사진은 없음 (입고 화면은 그대로)
    });
  });
}

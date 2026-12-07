/// 품목 바코드 (ERD 신규 '품목바코드')
///
/// 한 품목에 바코드를 여러 개 달 수 있다. (거래처·포장마다 바코드가 다를 수 있음)
/// [packQty]는 "이 바코드를 한 번 찍으면 품목의 기본단위로 몇"인지.
///   예) 달걀 30구 판 바코드 → 30 (개), 양파 15kg 망 바코드 → 15000 (g)
class ItemBarcode {
  ItemBarcode({required this.code, required this.itemId, this.supplierId = '', this.packQty = 1});

  final String code; // 바코드 번호 (문서 ID로도 사용)
  String itemId;
  String supplierId; // 비어 있으면 거래처 구분 없음
  double packQty;
}

/// 시연용 기본 바코드 (EAN-13). 거래처ID로 품목의 거래처를 정함: supA 한빛식자재 · supB 다온축산
/// 2001127000155 는 '식물성 휘핑크림'(명세표에 없는 잘못 온 상품) 라벨용으로 일부러 등록하지 않음
List<ItemBarcode> seedBarcodes() => [
      // A 한빛식자재
      ItemBarcode(code: '2001130000012', itemId: 'tomato', supplierId: 'supA', packQty: 1),
      ItemBarcode(code: '2001127000162', itemId: 'tomato', supplierId: 'supA', packQty: 20), // 토마토 20개 박스 (명세표 20개를 한 번에)
      ItemBarcode(code: '2001130000036', itemId: 'onion', supplierId: 'supA', packQty: 15000),
      ItemBarcode(code: '2001130000043', itemId: 'basil', supplierId: 'supA', packQty: 100),
      ItemBarcode(code: '2001130000050', itemId: 'lemon', supplierId: 'supA', packQty: 1000),
      ItemBarcode(code: '2001130000067', itemId: 'olive', supplierId: 'supA', packQty: 1000),
      ItemBarcode(code: '2001130000074', itemId: 'salt', supplierId: 'supA', packQty: 1000),
      ItemBarcode(code: '2001127000018', itemId: 'garlic', supplierId: 'supA', packQty: 1000),
      ItemBarcode(code: '2001127000025', itemId: 'cabbage', supplierId: 'supA', packQty: 2000),
      ItemBarcode(code: '2001127000032', itemId: 'pasta', supplierId: 'supA', packQty: 1000),
      ItemBarcode(code: '2001127000049', itemId: 'flour', supplierId: 'supA', packQty: 1000),
      ItemBarcode(code: '2001127000056', itemId: 'crumbs', supplierId: 'supA', packQty: 1000),
      ItemBarcode(code: '2001127000063', itemId: 'cutsauce', supplierId: 'supA', packQty: 2000),
      ItemBarcode(code: '2001127000070', itemId: 'sugar', supplierId: 'supA', packQty: 1000),
      ItemBarcode(code: '2001127000087', itemId: 'pepper', supplierId: 'supA', packQty: 50),
      // B 다온축산
      ItemBarcode(code: '2001127000094', itemId: 'pork', supplierId: 'supB', packQty: 1000),
      ItemBarcode(code: '2001127000100', itemId: 'bacon', supplierId: 'supB', packQty: 1000),
      ItemBarcode(code: '2001130000029', itemId: 'egg', supplierId: 'supB', packQty: 30),
      ItemBarcode(code: '2001127000117', itemId: 'butter', supplierId: 'supB', packQty: 450),
      ItemBarcode(code: '2001127000124', itemId: 'parmesan', supplierId: 'supB', packQty: 227),
      ItemBarcode(code: '2001127000131', itemId: 'cream', supplierId: 'supB', packQty: 1000),
      ItemBarcode(code: '2001127000148', itemId: 'milk', supplierId: 'supB', packQty: 1000),
    ];

/// 바코드 번호 형식 확인. 숫자·영문 4~32자 (EAN-13, Code128 등)
bool isValidBarcode(String code) => RegExp(r'^[0-9A-Za-z\-]{4,32}$').hasMatch(code);

// 픽고 최종 기획안 docx 생성
// 사용: node build_doc.js <그림 폴더> <v9 그림 폴더> <출력 docx>
const fs = require('fs');
const path = require('path');
const {
  Document, Packer, Paragraph, TextRun, ImageRun, Table, TableRow, TableCell, WidthType,
  AlignmentType, HeadingLevel, ShadingType, BorderStyle, LevelFormat, Footer, PageNumber,
  VerticalAlign, HeightRule,
} = require('docx');

const [BUILD, V9MEDIA, OUT] = process.argv.slice(2);
const FONT = '맑은 고딕';
const NAVY = '16326E';
const GRAY = '5B6B82';
const BORDER = 'C9D3E3';
const HEAD_BG = 'EAF0FB';
const FULL = 9360; // 본문 폭 (Letter, 여백 1인치)

// ---------- 글자 조각: **굵게**, [[확인 필요: …]] 노란 표시
function runs(text, o = {}) {
  return text.split(/(\*\*[^*]+\*\*|\[\[[^\]]+\]\])/).filter(Boolean).map((p) => {
    if (p.startsWith('**')) return new TextRun({ text: p.slice(2, -2), bold: true, font: FONT, size: o.size, color: o.color });
    if (p.startsWith('[[')) return new TextRun({ text: `[${p.slice(2, -2)}]`, bold: true, highlight: 'yellow', font: FONT, size: o.size });
    return new TextRun({ text: p, font: FONT, size: o.size, color: o.color, bold: o.bold });
  });
}

const H1 = (t) => new Paragraph({
  heading: HeadingLevel.HEADING_1,
  border: { bottom: { style: BorderStyle.SINGLE, size: 10, color: NAVY, space: 4 } },
  children: [new TextRun({ text: t, font: FONT })],
});
const H2 = (t) => new Paragraph({ heading: HeadingLevel.HEADING_2, children: [new TextRun({ text: `❍ ${t}`, font: FONT })] });
const P = (t, o = {}) => new Paragraph({ spacing: { after: 120 }, alignment: o.align, children: runs(t, o) });
const B = (t) => new Paragraph({ numbering: { reference: 'bullets', level: 0 }, spacing: { after: 80 }, children: runs(t) });
const N = (t, ref) => new Paragraph({ numbering: { reference: ref, level: 0 }, spacing: { after: 80 }, children: runs(t) });
const CAP = (t) => new Paragraph({ alignment: AlignmentType.CENTER, spacing: { before: 60, after: 240 }, children: runs(t, { size: 18, color: GRAY }) });

function pngSize(file) {
  const b = fs.readFileSync(file);
  return { w: b.readUInt32BE(16), h: b.readUInt32BE(20), data: b };
}
function IMG(file, widthPx = 600) {
  const { w, h, data } = pngSize(file);
  return new Paragraph({
    alignment: AlignmentType.CENTER,
    keepNext: true,
    spacing: { before: 120, after: 0 },
    children: [new ImageRun({ type: 'png', data, transformation: { width: widthPx, height: Math.round((widthPx * h) / w) } })],
  });
}

// ---------- 표
const cellBorders = {
  top: { style: BorderStyle.SINGLE, size: 4, color: BORDER },
  bottom: { style: BorderStyle.SINGLE, size: 4, color: BORDER },
  left: { style: BorderStyle.SINGLE, size: 4, color: BORDER },
  right: { style: BorderStyle.SINGLE, size: 4, color: BORDER },
};
function cell(text, width, o = {}) {
  return new TableCell({
    width: { size: width, type: WidthType.DXA },
    borders: cellBorders,
    shading: o.fill ? { type: ShadingType.CLEAR, color: 'auto', fill: o.fill } : undefined,
    margins: { top: 70, bottom: 70, left: 110, right: 110 },
    verticalAlign: o.vAlign || VerticalAlign.TOP,
    children: String(text).split('\n').map((line) => new Paragraph({
      alignment: o.align,
      spacing: { after: 40 },
      children: runs(line, { size: o.size || 19, bold: o.bold, color: o.color }),
    })),
  });
}
function TABLE(widths, header, rows, o = {}) {
  const total = widths.reduce((a, b) => a + b, 0);
  const trs = [];
  if (header) {
    trs.push(new TableRow({
      tableHeader: true,
      children: header.map((h, i) => cell(h, widths[i], { fill: HEAD_BG, bold: true, align: AlignmentType.CENTER, vAlign: VerticalAlign.CENTER })),
    }));
  }
  rows.forEach((r) => {
    trs.push(new TableRow({
      cantSplit: true,
      children: r.map((c, i) => cell(c, widths[i], { bold: o.firstBold && i === 0, fill: o.firstBold && i === 0 ? 'F6F8FC' : undefined })),
    }));
  });
  return new Table({ width: { size: total, type: WidthType.DXA }, columnWidths: widths, rows: trs });
}
const GAP = () => new Paragraph({ spacing: { after: 120 }, children: [] });

// 화면 캡처 자리 (4칸 x 2줄)
function SHOTS(labels) {
  const w = FULL / 4;
  const rows = [];
  for (let r = 0; r < labels.length; r += 4) {
    rows.push(new TableRow({
      height: { value: 2900, rule: HeightRule.ATLEAST },
      children: labels.slice(r, r + 4).map((l) => new TableCell({
        width: { size: w, type: WidthType.DXA },
        borders: cellBorders,
        shading: { type: ShadingType.CLEAR, color: 'auto', fill: 'F4F6F9' },
        verticalAlign: VerticalAlign.CENTER,
        children: [
          new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 60 }, children: runs('[화면 캡처]', { size: 18, color: GRAY }) }),
          new Paragraph({ alignment: AlignmentType.CENTER, children: runs(`**${l}**`, { size: 19 }) }),
        ],
      })),
    }));
  }
  return new Table({ width: { size: FULL, type: WidthType.DXA }, columnWidths: [w, w, w, w], rows });
}

// =====================================================================
const body = [];
const add = (...xs) => body.push(...xs);

// ---------- 표지 부분 (초기안과 같은 흐름)
add(
  new Paragraph({ heading: HeadingLevel.TITLE, children: [new TextRun({ text: '앱프로그래밍 작품 최종 기획안', font: FONT })] }),
  new Paragraph({ spacing: { after: 60 }, children: [new TextRun({ text: '픽고(PicGo)', font: FONT, size: 40, bold: true, color: '2563EB' })] }),
  new Paragraph({ spacing: { after: 240 }, children: [new TextRun({ text: '사진 한 장으로 입고하고, 팔면 자동으로 빠지고, 부족하면 발주까지', font: FONT, size: 26, color: GRAY })] }),
  TABLE([1800, 7560], null, [['팀원', '정용성, 장현건'], ['학과', '컴퓨터공학과']], { firstBold: true }),
  GAP(),
);

// ---------- 1. 작품 배경
add(
  H1('1. 작품 배경'),
  H2('소규모 매장 중심의 산업 구조'),
  B('**산업 구조:** 2025년 기준 종사자 5인 미만 기업은 약 702만 9천 개로, 전체 활동기업의 90.7%를 차지한다. (국가데이터처 2025년 기업생멸행정통계, 파이낸셜뉴스)'),
  B('**인력 여건:** 직원을 둔 음식점이 줄면서 사장님 혼자 감당하는 업무가 늘고 있다. (국가데이터처 2025년 기업생멸행정통계)'),
  IMG(path.join(V9MEDIA, 'image1.png'), 600),
  CAP('그림 1. 매장 운영 방식의 변화와 재고관리 필요성'),
  H2('식재료비 부담과 원가 관리의 중요성'),
  B('**비용 부담:** 일반음식점의 매출 대비 식재료비·인건비 비중은 2015년 58.8%에서 2024년 71.6%로 올랐다. (SBS Biz)'),
  B('**수익성 악화:** 식재료비 비중은 36.3%에서 40.7%로 늘었고, 영업이익률은 2020년 12.1%에서 2024년 8.7%로 떨어졌다. (농림축산식품부 2025 외식업체 경영실태조사)'),
  IMG(path.join(V9MEDIA, 'image2.png'), 600),
  CAP('그림 2. 소규모 음식점의 비용 부담 증가와 식재료 관리 필요성'),
  H2('자동화가 비어 있는 곳: 재고 관리'),
  B('**주문·결제는 자동화:** 키오스크 도입률이 4.5%에서 13.0%로 늘며 주문·결제 자동화가 퍼지고 있다. 하지만 식자재 입고·재고 확인·발주는 여전히 사장님이 손으로 한다. (농림축산식품부 2025 외식업체 경영실태조사)'),
  B('**디지털화의 효과:** 재료·상품 사입·발주, 스마트 오더, 고객관리 프로그램을 함께 쓰는 소상공인은 그렇지 않은 곳보다 매출이 25.6% 높았다. (이민정·김양중, 『GRI연구논총』 26(4), 2024)'),
  B('**도입 목적:** 소상공인이 디지털·AI 서비스를 도입하는 목적은 업무 효율 개선(68.8%)과 인건비 절감(47.3%)이다. (LG U+ 인사이트, 메트로신문)'),
  H2('프로젝트 방향'),
  B('재료가 들어오고(입고), 쓰이고(소모), 다시 주문되는(발주) 한 바퀴를 스마트폰 하나로 잇는다.'),
  B('사장님이 매번 입력하지 않아도 재고가 맞게 유지되고, 재료가 떨어지기 전에 발주할 수 있게 하는 것이 목표다.'),
);

// ---------- 2. 작품 개요
add(
  H1('2. 작품 개요'),
  H2('작품 소개'),
  B('**작품명:** 픽고(PicGo, Picture + Go)'),
  B('**한 문장 소개:** 발주한 대로 입고하면 재고가 들어오고, POS에서 팔면 레시피만큼 빠지고, 부족해지면 발주 문자 한 번으로 다음 입고가 예정되는 소규모 음식점용 재고 관리 앱'),
  B('**대상:** 혼자 또는 소수 인원으로 운영하는 5인 미만 소규모 식당'),
  B('**전제:** 판매는 픽고 웹 POS(홀·배달)로 받는다. 거래처 물건에는 거래명세표가 함께 오며, 명세표가 없으면 직접 입력한다.'),
  B('**개발 환경:** Flutter(Dart), Firebase(Authentication·Cloud Firestore·Hosting·AI Logic), Google ML Kit 한국어 글자 인식, Gemini, 공공데이터포털 aT 도·소매가격 API'),
  H2('기존 서비스와의 차별점'),
  TABLE([1900, 2000, 2200, 3260], ['비교 항목', '마켓봄', '원까', '픽고'], [
    ['식자재·재고 관리', '발주 거래 관리', '재료 원가 계산', '입고·판매·폐기·발주를 한 바퀴로 잇는 재고 관리'],
    ['명세서 활용', '수발주·거래 내역 기록', '명세서·영수증 OCR로 품목·가격 등록', '명세표 OCR로 단가를 기억하고, 단가 인상·주문 안 한 청구를 알림'],
    ['입고 수량 확인', '실물 확인 없음', '실물 확인 없음', '주문 수량과 받은 수량을 비교하고, 다르게 온 품목만 원탭으로 고침'],
  ], { firstBold: true }),
  H2('기대 효과'),
  B('**입고 부담 감소:** 발주한 대로 오면 [입고 승인] 한 번으로 끝나고, 다르게 온 품목만 고친다.'),
  B('**매입 단가 관리:** 명세표 단가를 기억해 단가 인상과 주문하지 않은 청구를 바로 알 수 있다.'),
  B('**품절·과잉 주문 감소:** 판매가 레시피만큼 바로 빠지고 안전재고 아래로 떨어지면 알려 주어, 재료가 떨어지기 전에 필요한 만큼만 발주할 수 있다.'),
  B('**설명할 수 있는 재고:** 모든 변동을 재고이력에 남겨 "왜 지금 이 수량인지"를 언제든 확인할 수 있다.'),
);

// ---------- 3. 재고 순환 구조와 주요 기능
add(
  H1('3. 재고 순환 구조와 주요 기능'),
  P('픽고는 **입고 → 소모 → 발주 → 다시 입고**로 계속 도는 한 바퀴 구조다. 세 단계에서 생긴 재고 변동은 모두 가운데의 재고이력에 쌓여, 지금 재고와 그 이유를 함께 보여 준다.'),
  IMG(path.join(BUILD, 'cycle.png'), 610),
  CAP('그림 3. 픽고 재고 순환 구조'),
  H2('단계별 역할'),
  TABLE([1150, 2900, 3110, 2200], ['단계', '사장님이 하는 일', '앱이 하는 일', '남는 기록'], [
    ['① 입고', '입고 예정에서 [주문대로 입고]를 누르고, 다르게 온 품목만 수량을 고친다. 필요하면 명세표를 찍는다.', '주문 수량을 받은 수량으로 미리 채우고, 명세표 단가를 이전 단가와 비교한다. 승인하면 재고를 늘린다.', '재고이력(입고·미입고·단가)\n입고기록'],
    ['② 소모', '웹 POS로 홀·배달 주문을 받는다. 폐기·추가 소모가 생기면 사유를 골라 입력한다.', '주문을 받아 메뉴 레시피 × 수량만큼 차감하고, 배달이면 용기도 차감한다.', '재고이력(판매·폐기·추가소모)\n주문 처리 결과'],
    ['③ 발주', '부족 품목과 수량을 확인하고 [발주 문자 보내기] 또는 [기록만]을 누른다.', '안전재고 아래 품목과 권장 수량을 계산하고, 거래처별 문자 초안을 만들어 입고 예정을 등록한다.', '재입고요청\n입고 예정'],
  ], { firstBold: true }),
  H2('① 입고 기능'),
  B('**주문대로 입고:** 발주에서 만든 입고 예정을 열면 받은 수량이 주문 수량으로 채워져 있다. 전부 주문대로 오면 [입고 승인] 한 번으로 끝나고, 덜 오거나 더 온 품목만 고치면 "덜 옴/더 옴"으로 표시된다. 덜 온 수량은 미입고로 기록된다.'),
  B('**명세표 가격 확인:** 명세표를 찍으면 품목별 단가를 읽어 이전 단가와 비교한다. 수량은 바꾸지 않으며, 단가가 1% 이상 바뀌면 "단가가 바뀌었어요", 주문하지 않은 품목이 청구되면 "주문하지 않은 품목이 청구됐어요"라고 알린다. 승인하면 바뀐 단가가 품목에 저장된다.'),
  B('**명세표로 한 번에 입고:** 주문 없이 들어온 물건은 명세표를 찍어 거래처·품목·수량을 한 화면에서 확인하고 확정한다. 처음 보는 거래처와 품목은 자동으로 등록되고, 받는 사람이 우리 가게가 아니면 한 번 더 확인한다.'),
  B('**중복 입고 차단:** 같은 거래처의 같은 명세표 번호, 또는 같은 날짜·품목·수량의 명세표는 다시 입고되지 않는다.'),
  B('**명세표 없이 입고:** 품목과 수량을 직접 입력하고, 줄마다 [확인]을 한 번 눌러 실물을 확인한다.'),
  H2('② 소모 기능'),
  B('**웹 POS 실시간 차감:** 웹 POS에서 받은 주문이 \'접수\'로 저장되면 앱이 바로 받아 메뉴 레시피만큼 재고를 줄인다. 레시피 단위(개·g·ml)는 재고 단위로 환산하고, 배달 주문은 배달 용기도 함께 차감한다.'),
  B('**한 번만 차감:** 재고 차감·판매 기록·주문 상태 변경을 Firestore 트랜잭션 하나로 묶어, 휴대폰 두 대가 같은 주문을 두 번 차감하지 않는다.'),
  B('**재고 부족 주문:** 재료가 모자라거나 연결되지 않은 메뉴가 있으면 주문 전체를 차감하지 않고 \'재고부족\'으로 표시해, 일부만 빠지는 일을 막는다.'),
  B('**추가 소모·폐기:** 조리 실수·폐기 등 정해진 사유를 골라 입력하며, 현재 재고보다 많이 뺄 수 없다.'),
  B('**재고 보정(관리자):** 실제 수량이 전산과 다르면 관리자 확인 후 실제 수량으로 고치고 보정 기록을 남긴다.'),
  H2('③ 발주 기능'),
  B('**부족 판단:** 현재 재고가 안전재고보다 적으면 부족 품목이다. 권장 발주 수량은 안전재고의 2배에서 현재 재고를 뺀 값이다.'),
  B('**부족 알림:** POS 판매로 안전재고 아래로 새로 내려간 품목을 휴대폰 상단 알림으로 알린다(안드로이드).'),
  B('**발주하기:** 부족 품목만 모아 수량을 정하면, 거래처별 발주 문자 초안이 채워진 상태로 휴대폰 문자 앱이 열린다. 전화로 주문했다면 [기록만]으로 남긴다.'),
  B('**입고 예정 생성:** 발주하면 그 거래처의 입고 예정이 바로 만들어져, 다음 입고 때 [주문대로 입고]로 이어진다.'),
  H2('순환을 돕는 기능'),
  B('**초기 가게정보 등록:** ① 거래처 → ② 재고 품목 → ③ 메뉴 순서로 등록한다. 거래처와 품목은 명세서 사진 한 장으로 한 번에 등록할 수 있다(재고 0으로 시작하고, 원하면 명세서 수량도 재고에 넣는다).'),
  B('**홈 \'우리 가게\' 카드:** 오늘 판매 건수와 자동 차감 횟수, 급한 품목 6개와 [부족 N개 발주], 메뉴별로 지금 재고로 만들 수 있는 개수·원가·마진, 거래처별 입고 예정·최근 입고를 한 카드에서 본다.'),
  B('**통계 기록:** 재고 흐름(입고 금액, 판매·폐기·추가소모로 빠진 재고, 입고와 소모 추이), 판매·입고, 가격·시세(최근 30일 단가 변동, 메뉴 원가·마진) 3개 탭으로 쌓인 기록을 그래프와 표로 보여 준다.'),
  B('**도매 시세:** 공공데이터포털 aT 도·소매가격을 조회해 재료값 추세를 참고한다. 마지막 조회 결과는 휴대폰에 저장한다.'),
  B('**AI 비서:** 재고·판매·원가 질문에 매장 데이터로 답한다(6장 참고).'),
);

// ---------- 4. 기획 변경 내역
add(
  H1('4. 기획 변경 내역'),
  P('초기 기획안(v9)은 "입고 검수"가 중심이었다. 교수님 피드백을 거치며 앱의 중심을 입고·소모·발주가 도는 한 바퀴로 옮겼고, 그 과정에서 기능을 더하기보다 덜어 냈다.'),
  H2('초기안과 최종안 비교'),
  TABLE([1500, 2350, 2350, 3160], ['항목', '초기 기획안 (v9)', '최종 기획안', '바꾼 이유'], [
    ['앱의 중심 흐름', '입고 검수 중심\n(명세표와 실물 대조 후 승인)', '입고 → 소모 → 발주가 도는 한 바퀴', '"절차가 많고 필요성이 낮다"(12/4)는 지적에, 발주에서 입고가 바로 이어지게 함'],
    ['판매 반영', '영업 마감 후 토스플레이스 엑셀 업로드', '픽고 웹 POS 주문을 바로 차감', '실시간 재고 갱신 요청(11/23)'],
    ['실물 확인', 'YOLO26n(토마토 개수·깨진 달걀) + 바코드 + 원탭', '원탭 확인만', '객체 인식 타당성 지적(10/31, 11/23)으로 YOLO 삭제(11/27). "명세서 하나만 인식하면 되는 앱"으로 정리하며 바코드 삭제(12/11)'],
    ['명세표 인식의 역할', '수량 대조(물건 확인)', '가격 확인(단가 기억, 인상·주문 안 한 청구 알림)', '앱이 발주했다면 올 물건은 이미 안다. 금액은 명세표에만 있어 매입 가격을 아는 유일한 입구(12/6)'],
    ['AI 모델', 'Gemma 4 E2B 온디바이스(약 2.4GB)', 'Gemini (Firebase AI Logic)', '11/27 교체 [[확인 필요: 바꾼 이유]]'],
    ['데이터 저장', 'SQLite(휴대폰 안)', 'Cloud Firestore(회원별 저장)', '회원 로그인, 웹 POS와 주문 공유 [[확인 필요: 바꾼 이유]]'],
    ['초기 세팅', '거래처·바코드·레시피를 미리 등록', '거래처·품목은 명세서 사진 한 장으로 등록', '"초기 세팅이 너무 많다"(12/6)'],
    ['재입고 요청', 'AI 챗봇 기능 ④ (3순위)', '발주 화면이 순환의 한 단계', '발주 중심 리빌딩(12/6)'],
    ['시각화', '8종 계획(1순위 5, 2순위 3)', '통계 기록 3탭 + 홈 \'우리 가게\' 카드', '"보관 데이터 수치화"(11/23)'],
  ], { firstBold: true }),
  H2('피드백과 대응'),
  TABLE([900, 3300, 5160], ['날짜', '지적·결정', '반영'], [
    ['10/31', '범위 축소, 객체 인식 타당성, DB·백엔드까지 평가, 충분한 페이지 수', '재고이력으로 "왜 이 수량인지" 추적, 등록 → 검증 → 차감 흐름에 집중'],
    ['11/23', '객체 인식 삭제, 명세표 인식률 향상, 보관 데이터 수치화, 실시간 재고 갱신', 'YOLO 삭제, OCR 보완(1080p 촬영, 명세표 양식 v5), 재고 대시보드, 웹 POS 실시간 차감(토스 정산 삭제)'],
    ['11/30', '"앱 흐름이 너무 어렵다"', '앱을 한 문장으로 설명할 수 있게 정리하고, 홈·입고를 단순화하는 방향을 정함'],
    ['12/4', '"절차가 많고, 감수할 필요성이 낮다"', '입고 3단계 간소화를 시도했으나 검수 기능이 사라져 되돌림. 비용(절차)과 가치(필요성)를 나눠 분석'],
    ['12/6', '"초기 세팅이 너무 많다"', '거래처 자동 등록, 바코드 등록 권유 제거, 발주 중심 리빌딩(주문대로 입고, 명세표 가격 확인)'],
    ['12/11', '마무리 정리', '홈 개편(프로필 카드 + \'우리 가게\' 카드), 바코드 완전 삭제, 사진으로 초기 등록, AI 엉뚱한 질문 거르기'],
  ], { firstBold: true }),
);

// ---------- 5. 시스템·데이터 구조
add(
  H1('5. 시스템·데이터 구조'),
  IMG(path.join(BUILD, 'arch.png'), 610),
  CAP('그림 4. 픽고 시스템 구조'),
  H2('구성 요소'),
  B('**픽고 앱(Flutter):** 사장님 휴대폰에서 동작한다. 하단 탭은 재고·입고·홈·AI·설정 5개이며, 명세표 글자 인식(ML Kit)은 휴대폰 안에서 처리한다.'),
  B('**웹 POS(Firebase Hosting):** 같은 계정으로 로그인해 홀·배달 주문을 받고, 주문을 \'접수\' 상태로 Firestore에 저장한다. 재고 차감은 앱이 한다.'),
  B('**Firebase:** Authentication으로 이메일·아이디 로그인을 처리하고, Cloud Firestore에 회원별 매장 데이터를 저장한다. AI Logic으로 Gemini를 부르며, API 키는 앱에 넣지 않는다.'),
  B('**외부 연동:** 공공데이터포털 aT 도·소매가격 API로 도매 시세를 받고, 발주 문자는 휴대폰 문자 앱으로 보낸다.'),
  H2('데이터 구조 (Cloud Firestore, users/{회원} 아래)'),
  TABLE([1500, 4860, 3000], ['데이터', '주요 내용', '쓰이는 곳'], [
    ['회원 문서', '아이디·업체명·대표자명, 입고 예정 목록, 배달 용기 기준', '로그인, 주문대로 입고, 배달 용기 차감'],
    ['품목', '이름·단위(개/g/ml)·현재 재고·안전재고·보관 방법·개당 무게·매입 단가·이전 단가·단가 변경일·거래처', '재고 표시, 부족 판단, 원가 계산'],
    ['거래처', '거래처명·전화번호·업태·사업자등록번호', '명세표 자동 등록, 발주 문자'],
    ['메뉴', '메뉴명·POS 상품명·판매가·레시피(품목·양·단위)', '판매 차감, 원가·마진'],
    ['재고이력', '품목·변동 수량·변동 후 재고·사유·구분(입고/판매/폐기/추가소모/보정/단가/미입고/반품)·일시', '모든 재고 변동의 근거, 통계'],
    ['입고기록', '명세표 번호·거래처·품목 수·불일치 내역·명세표 지문·처리 시간', '입고 이력, 중복 입고 차단'],
    ['주문', '주문번호·채널(홀/배달)·품목·상태(접수 → 처리됨/재고부족)·차감 내역', '웹 POS와 앱 연결'],
    ['재입고요청', '거래처명·전화번호·요청 품목·문자 내용·요청 일시', '발주 기록'],
    ['usernames (최상위)', '아이디 → 회원 ID·이메일', '아이디 로그인'],
  ], { firstBold: true }),
  H2('설계 원칙'),
  B('**재고이력:** 현재 재고만 저장하지 않고 변동마다 변동 후 재고와 사유를 남긴다. 그래서 "왜 지금 이 수량인지"를 설명할 수 있고, 통계 화면도 이 기록으로 그린다. 단가 변동도 수량 변화가 0인 \'단가\' 기록으로 남긴다.'),
  B('**회원별 분리:** 모든 매장 데이터를 users/{회원} 아래에 저장해 다른 가게 데이터와 섞이지 않는다.'),
  B('**중복 방지:** 판매 차감은 트랜잭션으로, 명세표 입고는 명세표 번호·지문으로 한 번만 반영한다.'),
);

// ---------- 6. AI 사용과 안전장치
add(
  H1('6. AI 사용과 안전장치'),
  H2('AI를 쓰는 곳'),
  TABLE([1900, 3500, 3960], ['어디에', '무엇을', '어떻게'], [
    ['명세표 글자 인식', '거래처·사업자번호·명세표 번호·날짜, 품목·규격·수량·단가·금액', 'Google ML Kit 한국어 인식, 휴대폰 안에서 처리'],
    ['손글씨 명세표 정리', '글자 인식 결과가 약할 때 품목 표로 정리', 'Gemini에 인식된 글자만 보냄(사진은 보내지 않음, 2,500자 이내). 결과에 \'꼭 확인\' 표시'],
    ['AI 비서', '재고·판매·원가 질문 답변, 레시피·옵션 변경 제안', 'Gemini(Firebase AI Logic). 답이 오는 모델을 자동으로 고르고, 답이 흔들리지 않게 낮은 temperature(0.2) 사용'],
  ], { firstBold: true }),
  H2('AI 비서의 안전장치'),
  N('**질문 거르기:** 재고·매장 관련 단어나 등록한 품목·메뉴·거래처 이름이 없는 질문은 AI에 보내지 않는다. 이때는 매장 데이터도 밖으로 나가지 않는다.', 'safety'),
  N('**관련 없는 질문 차단:** AI 규칙에 "관련 없는 질문이면 OFF_TOPIC만 답하라"를 넣었다.', 'safety'),
  N('**답 검사:** 매장 데이터에 없는 숫자, 앱이 하지 않은 일(주문·문자·저장)을 했다는 말, 매장에 없는 식재료 이름이 들어간 답은 보여 주지 않는다.', 'safety'),
  N('**바꾸기 전 확인:** 레시피·옵션 변경은 앱이 내용을 정리해 [적용]/[취소]로 보여 주고, 사장님이 [적용]을 눌러야 반영된다.', 'safety'),
  H2('처리 원칙'),
  B('숫자는 AI가 추측하지 않고, 앱이 넘긴 매장 데이터로만 답한다.'),
  B('AI 결과는 언제나 사장님 확인을 거쳐 데이터에 반영한다.'),
);

// ---------- 7. 화면 구성과 시연 흐름
add(
  H1('7. 화면 구성과 시연 흐름'),
  H2('화면 구성'),
  TABLE([1300, 4300, 3760], ['구분', '화면', '하는 일'], [
    ['시작', '스플래시 → 안내(첫 실행) → 로그인·회원가입', '이메일 또는 아이디로 로그인'],
    ['홈', '프로필 카드, 초기 가게정보 등록 카드 → 등록 후 \'우리 가게\' 카드', '오늘 판매, 급한 품목, 메뉴별 가능 수량, 거래처별 입고 예정'],
    ['입고', '입고 예정, 주문대로 입고, 명세표로 한 번에 입고, 명세표 없이 입고', '받은 수량 확인, 명세표 가격 확인'],
    ['재고', '품목 목록·상세, 품목 추가, 추가 소모·폐기, 재고 보정', '현재 재고와 이력 확인'],
    ['AI', 'AI 비서', '재고 질문, 레시피 변경 제안'],
    ['설정', '거래처·메뉴 관리, 초기 등록, 통계 기록(3탭), 발주하기, 도매 시세, 계정, 시연 데이터', '관리와 조회'],
    ['웹 POS', '홀·배달 주문 화면(브라우저)', '주문 접수'],
  ], { firstBold: true }),
  H2('시연 흐름: 하루 한 바퀴'),
  TABLE([700, 1400, 2200, 5060], ['순서', '순환 단계', '화면', '보여 줄 것'], [
    ['1', '소모', '웹 POS → 앱', '크림파스타 주문(홀·배달) → 생크림·우유 등이 레시피만큼 바로 차감되고, 배달 용기도 차감'],
    ['2', '소모 → 발주', '상단 알림, 홈 \'우리 가게\'', '생크림이 안전재고 아래로 → 부족 알림, [부족 N개 발주]'],
    ['3', '발주', '발주하기', '권장 수량 확인 → 발주 문자 초안 → 입고 예정 생성'],
    ['4', '입고', '입고 탭', '(다음 날) [주문대로 입고], 한 품목이 덜 옴 → 그 품목만 고치고 승인'],
    ['5', '입고', '명세표 촬영', '"생크림 단가 +10%", "주문하지 않은 휘핑크림 청구" 알림'],
    ['6', '확인', '통계 기록, AI 비서', '재고 흐름 그래프, "생크림 얼마나 남았어?" 질문'],
  ]),
  H2('주요 화면'),
  P('[[확인 필요: 실제 화면 캡처를 아래 칸에 넣기]]'),
  SHOTS(['홈 \'우리 가게\'', '입고 예정', '받은 수량 확인', '명세표 가격 알림', '발주하기', '웹 POS', '통계 기록', 'AI 비서']),
  GAP(),
);

// ---------- 8. 기타
add(
  H1('8. 기타'),
  H2('한계와 향후 계획'),
  TABLE([2000, 3760, 3600], ['한계', '지금 상태', '향후 계획'], [
    ['앱이 켜져 있을 때만 차감', '서버가 없어 주문은 앱을 열 때까지 \'접수\'로 기다린다.', '서버(Cloud Functions 등)에서 차감'],
    ['덜 온 수량 관리', '미입고로 기록만 하고, 입고 예정은 끝난다.', '남은 수량을 다음 입고 예정으로 넘김'],
    ['메뉴 옵션', '옵션 규칙은 저장되지만 차감에는 아직 반영되지 않는다.', '옵션별 재료 제외·추가를 차감에 반영'],
    ['부족 알림', '안드로이드만 지원한다.', 'iOS 알림 지원'],
    ['관리자 확인', '보정 메뉴 비밀번호가 앱에 고정돼 있다.', '사장님별 비밀번호(해시값 저장)'],
    ['승인된 입고 되돌리기', '보정 메뉴로만 고칠 수 있다.', '취소 기록을 남기는 되돌리기 기능'],
    ['POS 연동', '픽고 웹 POS를 쓰는 매장을 전제로 한다.', '실제 POS(토스플레이스 등)와 연동'],
  ], { firstBold: true }),
  H2('역할 분담'),
  B('**정용성(백엔드):** 데이터 구조와 Firestore 연동, 입고·차감·발주 처리, AI 연동 [[확인 필요: 세부 역할]]'),
  B('**장현건(프론트엔드):** 화면 구성과 디자인, 재고 대시보드 [[확인 필요: 세부 역할]]'),
  H2('진행 일정 (계획과 실제)'),
  B('**계획:** 초기안은 2명·4주 일정이었다(1주 설계 → 2주 입고 → 3주 정산·챗봇 → 4주 통합·시연).'),
  B('**실제:** 아래와 같이 진행했다. 방향 전환의 자세한 내용은 4장에 정리했다.'),
  TABLE([1900, 1500, 5960], ['기간', '단계', '한 일'], [
    ['10월', '기획', '주제 확정, 기획안 v7~v9, ERD 설계'],
    ['11월 초~중순', '1차 구현', 'HTML 시안 18개 화면 → Flutter 이식, 초기안 기능 대부분 구현'],
    ['11/23~12/6', '방향 전환', '피드백을 반영해 기능을 정리하고 발주 중심으로 리빌딩'],
    ['12/11~', '마무리', '홈 개편, 시연 준비(휴대폰 실시간 시연 + 영상 제출)'],
  ], { firstBold: true }),
  H2('참고자료'),
  P('**프로젝트 배경 및 기존 서비스**'),
  B('이민정·김양중(2024), 소상공인 디지털전환이 매출에 미치는 영향, GRI연구논총 26(4), 241–258'),
  B('농림축산식품부, 외식업체 경영실태조사 관련 보도자료'),
  B('마켓봄 공식 홈페이지 — 기존 서비스 비교'),
  B('원가 계산기 원까 공식 앱 소개 — 기존 서비스 비교'),
  P('**작품배경 통계·기사**'),
  B('아시아경제(2021), \'나 홀로 장사\' 자영업자 29개월째 늘었다'),
  B('더팩트(2022), 고용원 없는 자영업자 14년 만에 최대'),
  B('이투데이(2021), 직원 잘라 버텼나…1인 자영업, 2001년 이후 최다 증가'),
  B('이투데이(2022), 숙박·음식업 종사자 5년새 9만7000명 감소 (통계청 2020년 경제총조사)'),
  B('파이낸셜뉴스(2026), 지난해 1인 종사 활동기업만 증가 (국가데이터처 2025년 기업생멸행정통계)'),
  B('한국노동연구원(2025), 노동리뷰 2025년 1월호 음식점 및 주점업 이슈분석'),
  B('SBS Biz(2026), 단골가게 문 닫은 이유…\'팔면 팔수록 남는 게 없다\''),
  B('FSR Magazine, Save Your Restaurant Thousands Following One System'),
  B('이투데이(2021), 자영업자, 하루 평균 10시간 일한다'),
  B('쿠키뉴스(2021), 소상공인‧자영업자 10명 중 4명 하루 10시간 일한다'),
  B('LG U+ 인사이트, 소상공인 디지털·AI 서비스 도입 현황'),
  B('메트로신문(2024), "소상공인도 AI 시대"…\'효율성·매출\' 두 마리 토끼 잡는다'),
  B('경기일보(2025), 소상공인 성장 발판 (한국외식산업연구원 스마트 기술 도입 실태조사)'),
  P('**개발 도구·API**'),
  B('Flutter 공식 문서'),
  B('Firebase Authentication · Cloud Firestore · Firebase Hosting · Firebase AI Logic 공식 문서'),
  B('Google ML Kit Text Recognition v2 공식 문서'),
  B('공공데이터포털, 한국농수산식품유통공사 최근일자 도·소매가격정보'),
  P('**도매 시세 및 수급 차질**'),
  B('뉴시스(2020), 토마토 10㎏ 도매가 전달보다 두배 급등'),
  B('서울신문(2024), 토마토·양상추 빠진 햄버거'),
  B('이투데이(2025), 이상기후에 흔들리는 외식업 공급망'),
  B('파이낸셜뉴스(2026), 폭우 뒤 폭염…채솟값 치솟고'),
);

// =====================================================================
const doc = new Document({
  creator: '픽고 팀',
  title: '픽고 최종 기획안',
  styles: {
    default: {
      document: { run: { font: FONT, size: 22 }, paragraph: { spacing: { line: 288 } } },
    },
    paragraphStyles: [
      { id: 'Title', name: 'Title', basedOn: 'Normal', next: 'Normal', quickFormat: true,
        run: { font: FONT, size: 52, bold: true, color: '16263C' }, paragraph: { spacing: { before: 0, after: 120 }, keepNext: true } },
      { id: 'Heading1', name: 'Heading 1', basedOn: 'Normal', next: 'Normal', quickFormat: true,
        run: { font: FONT, size: 30, bold: true, color: NAVY }, paragraph: { spacing: { before: 420, after: 160 }, keepNext: true, outlineLevel: 0 } },
      { id: 'Heading2', name: 'Heading 2', basedOn: 'Normal', next: 'Normal', quickFormat: true,
        run: { font: FONT, size: 23, bold: true, color: '1F2A44' }, paragraph: { spacing: { before: 260, after: 100 }, keepNext: true, outlineLevel: 1 } },
    ],
  },
  numbering: {
    config: [
      { reference: 'bullets', levels: [{ level: 0, format: LevelFormat.BULLET, text: '•', alignment: AlignmentType.LEFT,
        style: { paragraph: { indent: { left: 420, hanging: 260 } } } }] },
      { reference: 'safety', levels: [{ level: 0, format: LevelFormat.DECIMAL, text: '%1.', alignment: AlignmentType.LEFT,
        style: { paragraph: { indent: { left: 420, hanging: 300 } } } }] },
    ],
  },
  sections: [{
    properties: { page: { size: { width: 12240, height: 15840 }, margin: { top: 1440, right: 1440, bottom: 1440, left: 1440 } } },
    footers: {
      default: new Footer({ children: [new Paragraph({ alignment: AlignmentType.CENTER, children: [
        new TextRun({ children: ['- ', PageNumber.CURRENT, ' -'], font: FONT, size: 18, color: GRAY }),
      ] })] }),
    },
    children: body,
  }],
});

Packer.toBuffer(doc).then((buf) => {
  fs.writeFileSync(OUT, buf);
  console.log('written', OUT, buf.length);
});

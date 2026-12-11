import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager
from matplotlib.patches import FancyBboxPatch, Circle, FancyArrowPatch

out_dir = sys.argv[1]
font_manager.fontManager.addfont("C:/Windows/Fonts/malgun.ttf")
font_manager.fontManager.addfont("C:/Windows/Fonts/malgunbd.ttf")
plt.rcParams["font.family"] = "Malgun Gothic"

NAVY = "#16326E"
BLUE = "#2563EB"
BLUE_BG = "#EEF3FF"
TEAL = "#1F997A"
TEAL_BG = "#EAF8F2"
ORANGE = "#E8590C"
ORANGE_BG = "#FFF1E8"
INK = "#16263C"
MUTED = "#5B6B82"
LINE = "#D5DEEC"


def card(ax, x, y, w, h, fc, ec, lw=1.6, r=1.6, z=2):
    p = FancyBboxPatch((x, y), w, h, boxstyle=f"round,pad=0,rounding_size={r}",
                       fc=fc, ec=ec, lw=lw, zorder=z)
    ax.add_patch(p)
    return p


def title_bar(ax, W, H, title, sub):
    card(ax, 0, H - 7.2, W, 7.2, NAVY, NAVY, r=1.2)
    ax.text(2.2, H - 3.0, title, color="white", fontsize=19, fontweight="bold", va="center")
    ax.text(W - 2.2, H - 3.0, sub, color="#C9D6F2", fontsize=11.5, va="center", ha="right")


def new_canvas(W, H, inch_w=13.0):
    fig = plt.figure(figsize=(inch_w, inch_w * H / W), dpi=170)
    ax = fig.add_axes([0, 0, 1, 1])
    ax.set_xlim(0, W)
    ax.set_ylim(0, H)
    ax.set_aspect("equal")
    ax.axis("off")
    return fig, ax


# ---------------------------------------------------------------- 1) 재고 순환 사이클
def cycle():
    W, H = 100, 66
    fig, ax = new_canvas(W, H)
    title_bar(ax, W, H, "픽고 재고 순환 구조", "입고 → 소모 → 발주 → 다시 입고, 모든 변동은 재고이력에 쌓인다")

    cx, cy = 50, 27

    # 가운데: 재고 · 재고이력
    ax.add_patch(Circle((cx, cy), 9.2, fc="white", ec=NAVY, lw=2.2, zorder=3))
    ax.add_patch(Circle((cx, cy), 8.0, fc=BLUE_BG, ec="none", zorder=3))
    ax.text(cx, cy + 3.2, "재고 · 재고이력", ha="center", va="center", fontsize=14, fontweight="bold", color=NAVY, zorder=4)
    ax.text(cx, cy - 0.4, "지금 몇 개인지 +", ha="center", va="center", fontsize=10, color=INK, zorder=4)
    ax.text(cx, cy - 3.0, "왜 이 수량인지", ha="center", va="center", fontsize=10, color=INK, zorder=4)

    stages = [
        # (x, y, w, h, 번호·이름, 색, 배경, 줄들, 재고 변화, 남는 기록)
        (34, 40.5, 32, 17.0, "① 입고", BLUE, BLUE_BG,
         ["주문대로 입고: 다르게 온 품목만 고침", "명세표 촬영: 단가 기억, 인상·과청구 알림"], "재고 ↑",
         "기록: 입고 · 미입고 · 단가"),
        (64, 8.0, 33, 17.0, "② 소모", TEAL, TEAL_BG,
         ["웹 POS 주문 → 레시피만큼 자동 차감", "폐기·추가 소모는 직접 입력"], "재고 ↓",
         "기록: 판매 · 폐기 · 추가소모"),
        (3, 8.0, 33, 17.0, "③ 발주", ORANGE, ORANGE_BG,
         ["안전재고 아래로 → 부족 알림", "발주 문자 한 번 → 입고 예정 생성"], "다음 입고 준비",
         "기록: 재입고요청 · 입고 예정"),
    ]
    for x, y, w, h, name, col, bg, lines, delta, rec in stages:
        card(ax, x, y, w, h, "white", col, lw=2.0)
        card(ax, x, y + h - 4.6, w, 4.6, col, col, lw=0, r=1.6, z=3)
        ax.add_patch(FancyBboxPatch((x, y + h - 4.6), w, 2.0, boxstyle="square,pad=0", fc=col, ec="none", zorder=3))
        ax.text(x + 1.6, y + h - 2.3, name, color="white", fontsize=14, fontweight="bold", va="center", zorder=4)
        ax.text(x + w - 1.6, y + h - 2.3, delta, color="white", fontsize=10.5, va="center", ha="right", zorder=4)
        for i, t in enumerate(lines):
            ax.text(x + 1.6, y + h - 7.4 - i * 3.6, "• " + t, fontsize=10.2, color=INK, va="center", zorder=4)
        ax.text(x + 1.6, y + 2.2, rec, fontsize=9.4, color=col, va="center", zorder=4,
                bbox=dict(boxstyle="round,pad=0.3", fc=bg, ec="none"))

    # 바깥 순환 화살표 (시계 방향)
    def arrow(p0, p1, rad, label, lx, ly, col):
        a = FancyArrowPatch(p0, p1, connectionstyle=f"arc3,rad={rad}", arrowstyle="-|>,head_length=1.6,head_width=1.0",
                            mutation_scale=10, lw=3.2, color=col, zorder=1)
        ax.add_patch(a)
        ax.text(lx, ly, label, fontsize=10.5, color=col, fontweight="bold", ha="center", va="center",
                bbox=dict(boxstyle="round,pad=0.35", fc="white", ec=col, lw=1.0), zorder=5)

    arrow((67, 49), (86, 26.5), -0.38, "들어온 재료로 판매", 88, 42, TEAL)
    arrow((63, 11.0), (37, 11.0), -0.32, "안전재고 아래로 떨어지면", 50, 3.4, ORANGE)
    arrow((13, 26.5), (33, 49), -0.38, "주문한 물건이 도착하면", 12, 42, BLUE)

    # 가운데로 쌓이는 기록 (점선)
    for (sx, sy) in [(50, 40.5), (64, 19.0), (36, 19.0)]:
        ex, ey = cx + (sx - cx), cy + (sy - cy)
        d = ((ex - cx) ** 2 + (ey - cy) ** 2) ** 0.5
        tx, ty = cx + (sx - cx) * 9.6 / d, cy + (sy - cy) * 9.6 / d
        ax.add_patch(FancyArrowPatch((sx, sy), (tx, ty),
                                     arrowstyle="-|>,head_length=1.0,head_width=0.6", mutation_scale=10,
                                     lw=1.3, ls=(0, (3, 2)), color=MUTED, zorder=2))

    fig.savefig(f"{out_dir}/cycle.png", dpi=170, facecolor="white")
    plt.close(fig)


# ---------------------------------------------------------------- 2) 시스템 구조
def arch():
    W, H = 100, 62
    fig, ax = new_canvas(W, H)
    title_bar(ax, W, H, "픽고 시스템 구조", "휴대폰 앱 · 웹 POS · Firebase · 외부 API")

    def box(x, y, w, h, head, lines, col, bg, fs=10.2):
        card(ax, x, y, w, h, bg, col, lw=1.8)
        ax.text(x + 1.5, y + h - 2.6, head, fontsize=12.5, fontweight="bold", color=col, va="center", zorder=4)
        for i, t in enumerate(lines):
            ax.text(x + 1.5, y + h - 6.2 - i * 3.3, t, fontsize=fs, color=INK, va="center", zorder=4)

    # 왼쪽: 웹 POS, 픽고 앱, 외부
    box(3, 41, 38, 12, "웹 POS  (Firebase Hosting)", ["홀·배달 주문을 받아 '접수'로 기록", "앱과 같은 계정으로 로그인, 차감은 하지 않음"], TEAL, TEAL_BG)
    box(3, 14.5, 41, 22.5, "픽고 앱  (Flutter · 사장님 휴대폰)",
        ["하단 탭: 재고 · 입고 · 홈 · AI · 설정",
         "명세표 글자 인식: Google ML Kit (휴대폰 안)",
         "'접수' 주문 감시 → 레시피만큼 재고 차감",
         "부족 알림 · 발주 문자 초안 · 입고 예정",
         "통계 기록 · 원가/마진 · 도매 시세"], BLUE, BLUE_BG)
    box(3, 2, 19.5, 9, "공공데이터포털", ["aT 도·소매가격 API"], MUTED, "#F4F6F9", fs=9.6)
    box(24.5, 2, 19.5, 9, "휴대폰 문자 앱", ["발주 문자 → 거래처"], ORANGE, ORANGE_BG, fs=9.6)

    # 오른쪽: Firebase
    card(ax, 56, 2, 41, 51, "#FFF8EC", "#D98E04", lw=2.0)
    ax.text(58, 50.0, "Firebase  (Google 클라우드)", fontsize=13, fontweight="bold", color="#A86A00", va="center")
    box(58.5, 39.5, 36, 8, "Authentication", ["이메일 · 아이디 로그인 (회원별 데이터 분리)"], NAVY, "white", fs=9.6)
    box(58.5, 17, 36, 20.5, "Cloud Firestore",
        ["users/{회원}/", "  품목 · 거래처 · 메뉴(레시피)", "  재고이력 · 입고기록 · 주문 · 재입고요청", "  회원 문서: 입고 예정 · 배달 용기 기준"], NAVY, "white", fs=9.6)
    box(58.5, 3.5, 36, 12, "AI Logic  (Gemini)", ["AI 비서 답변 · 손글씨 명세표 정리", "API 키는 앱에 넣지 않음"], NAVY, "white", fs=9.6)

    def arrow(p0, p1, label, lx, ly, col, both=False, rad=0.0):
        style = "<|-|>,head_length=1.2,head_width=0.8" if both else "-|>,head_length=1.2,head_width=0.8"
        ax.add_patch(FancyArrowPatch(p0, p1, arrowstyle=style, mutation_scale=10, lw=2.2, color=col,
                                     connectionstyle=f"arc3,rad={rad}", zorder=5))
        if label:
            ax.text(lx, ly, label, fontsize=9.4, color=col, ha="center", va="center", fontweight="bold",
                    bbox=dict(boxstyle="round,pad=0.3", fc="white", ec=col, lw=0.8), zorder=6)

    arrow((41, 47), (58.5, 33), "주문 '접수' 저장", 49.5, 44.5, TEAL, rad=-0.15)
    arrow((44, 27), (58.5, 27), "실시간 감시 · 차감", 51.2, 29.6, BLUE, both=True)
    arrow((44, 19), (58.5, 10), "질문 + 매장 숫자", 50.5, 15.6, NAVY, rad=0.12)
    arrow((12.75, 11), (12.75, 14.5), "", 0, 0, MUTED)
    arrow((34, 14.5), (34, 11), "", 0, 0, ORANGE)

    fig.savefig(f"{out_dir}/arch.png", dpi=170, facecolor="white")
    plt.close(fig)


cycle()
arch()
print("ok")

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'screens/auth_gate.dart';
import 'screens/chat_screen.dart';
import 'screens/home_screen.dart';
import 'screens/intake_screen.dart';
import 'screens/restock_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/stock_screen.dart';
import 'services/notify_service.dart';
import 'state/app_state.dart';
import 'theme/app_colors.dart';
import 'widgets/app_icon.dart';
import 'widgets/form_parts.dart' show LeaveGuard, ShellScope;

void main() {
  runApp(
    ChangeNotifierProvider(create: (_) => AppState(), child: const PicGoApp()),
  );
}

class PicGoApp extends StatelessWidget {
  const PicGoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '픽고 PicGo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.blue,
          surface: Colors.white,
        ),
        scaffoldBackgroundColor: AppColors.pageBg,
      ),
      // 시작: 스플래시(Firebase 연결) → 온보딩 → 로그인 여부 확인 → 홈
      home: SplashScreen(
        homeBuilder: (_) => AuthGate(homeBuilder: (_) => const MainShell()),
      ),
    );
  }
}

/// 상단 고정 바(뒤로·홈) + 탭 본문 + 하단 메뉴 (HTML의 .phone 전체 틀)
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  /// 탭 안쪽 화면 이동용 Navigator. 설정·통계 같은 새 화면도 이 안에서 열려서 위·아래 메뉴가 항상 보인다.
  static final navKey = GlobalKey<NavigatorState>();

  /// 뒤로: 열린 새 화면 닫기 → 단계·상세 되돌리기 → 홈
  static bool goBack(AppState s) {
    final nav = navKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.maybePop();
      return true;
    }
    return s.handleBack();
  }

  /// 홈: 열린 화면을 모두 닫고 홈 탭으로
  static void goHome(AppState s) {
    navKey.currentState?.popUntil((r) => r.isFirst);
    s.setTab(AppState.tabHome);
  }

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  static const _pages = <Widget>[
    HomeScreen(),
    IntakeScreen(),
    StockScreen(),
    ChatScreen(),
  ];

  late final AppState _state = context.read<AppState>();
  Timer? _syncTimer;
  String? _lastUid;

  @override
  void initState() {
    super.initState();
    _state.orderNotice.addListener(_showOrderNotice);
    _state.addListener(_onStateChanged);
    NotifyService.opened.addListener(_openFromNotice);
    // 상단 알림 준비 (처음 한 번 권한 요청) → 발주일 알림 예약 · 알림을 눌러 켜졌으면 발주 화면
    NotifyService.init().then((_) {
      if (!mounted) return;
      _onStateChanged();
      _openFromNotice();
    });
  }

  bool get _storeReady => _state.storeUid != null && !_state.storeLoading;

  /// 재고·거래처가 바뀌면 잠시 뒤(몰아서 한 번) 정기 발주일 알림을 다시 예약. 로그아웃하면 예약을 지움
  void _onStateChanged() {
    final uid = _state.storeUid;
    if (uid == null && _lastUid != null && !_state.storeLoading) {
      _syncTimer?.cancel();
      NotifyService.syncOrderDays(null, const []);
    }
    _lastUid = uid;
    if (_storeReady) {
      _state.syncReplyWatch(); // 12/13: 답을 기다리는 긴급 발주가 있으면 그 거래처 답장 문자를 받음
      _syncTimer?.cancel();
      _syncTimer = Timer(const Duration(seconds: 2), () {
        if (mounted && _storeReady) NotifyService.syncOrderDays(_state.storeUid, _state.orderDayPlans);
      });
      _openFromNotice();
    }
  }

  /// 상단 알림의 [발주하기]·[긴급 발주](또는 알림 본문)를 눌렀으면 그 거래처·품목이 채워진 발주 화면을 연다
  void _openFromNotice() {
    final link = NotifyService.opened.value;
    if (link == null || !mounted || !_storeReady) return; // 매장 정보를 다 불러오면 다시 시도
    final nav = MainShell.navKey.currentState;
    if (nav == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openFromNotice());
      return;
    }
    NotifyService.opened.value = null;
    nav.push(MaterialPageRoute(
      builder: (_) => RestockScreen(
        supplierId: link.supplierId.isEmpty ? null : link.supplierId,
        itemIds: link.itemIds,
        urgent: link.urgent,
        planId: link.planId.isEmpty ? null : link.planId,
      ),
    ));
  }

  /// 웹 POS 주문을 처리하면 어느 화면에 있든 아래에 알림
  void _showOrderNotice() {
    final msg = _state.orderNotice.value;
    if (msg == null || !mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Row(children: [
        const Icon(Icons.point_of_sale_rounded, color: Colors.white, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
      ]),
      backgroundColor: msg.startsWith('주문을 처리하지 못했습니다') ? const Color(0xFFB4232A) : const Color(0xFF1F7A5C),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      duration: const Duration(seconds: 4),
    ));
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _state.orderNotice.removeListener(_showOrderNotice);
    _state.removeListener(_onStateChanged);
    NotifyService.opened.removeListener(_openFromNotice);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();

    // 뒤로가기: 상세 → 목록, 이전 단계, 홈 순서로 돌아가고 홈에서만 앱 종료
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // 흰 화면 위에서 상태바 글자·아이콘이 잘 보이도록 어두운 색으로
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          // 위에 열린 화면이 없으면, 뒤로가기를 직접 처리하는 화면(명세서로 한 번에 입고)에 먼저 물어봄
          if (!(MainShell.navKey.currentState?.canPop() ?? false) && await LeaveGuard.handleBack()) return;
          if (!MainShell.goBack(s)) SystemNavigator.pop();
        },
        child: Scaffold(
          backgroundColor: AppColors.pageBg,
          body: SafeArea(
            bottom: false,
            // 12/11: 상단 고정 바(뒤로·홈 버튼, 날짜·기온)를 뺌. 뒤로가기는 휴대폰 뒤로 버튼(위 PopScope)으로
            child: ShellScope(
              child: Navigator(
                key: MainShell.navKey,
                onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => const _TabBody(pages: _pages)),
              ),
            ),
          ),
          bottomNavigationBar: const _BottomNav(),
        ),
      ),
    );
  }
}

/// 지금 고른 탭의 화면
class _TabBody extends StatelessWidget {
  const _TabBody({required this.pages});
  final List<Widget> pages;

  @override
  Widget build(BuildContext context) => IndexedStack(index: context.watch<AppState>().tab, children: pages);
}

/// 하단 메뉴 5칸 (.bottom-nav): 재고 · 입고 · 홈 · AI 탭 + 설정(매장 설정 화면 열기)
/// 토스 마감 정산 탭은 POS 실시간 차감으로 대체되어 뺌
class _BottomNav extends StatelessWidget {
  const _BottomNav();

  /// 하단 '설정'으로 연 매장 설정 화면이 열려 있는지 (그동안 '설정' 칸을 파랗게)
  static final settingsOpen = ValueNotifier(false);

  static Future<void> _openSettings() async {
    if (MainShell.navKey.currentState == null || settingsOpen.value) return;
    if (!await LeaveGuard.confirm()) return; // 명세서 등록 결과처럼 나가기 전에 물어볼 화면
    final nav = MainShell.navKey.currentState;
    if (nav == null || settingsOpen.value) return;
    nav.popUntil((r) => r.isFirst);
    settingsOpen.value = true;
    nav.push(MaterialPageRoute(builder: (_) => const SettingsScreen())).whenComplete(() => settingsOpen.value = false);
  }

  // (화면 번호, 아이콘, 이름): 홈을 가운데로. 화면 번호(AppState.tab*)는 그대로
  static const _items = [
    (AppState.tabStock, 'box', '재고'),
    (AppState.tabIntake, 'scan', '입고'),
    (AppState.tabHome, 'home', '홈'),
    (AppState.tabAi, 'bot', 'AI'),
  ];

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 7, 6, 8),
          child: ValueListenableBuilder(
            valueListenable: settingsOpen,
            builder: (context, inSettings, _) => Row(
              children: [
                for (final (tab, icon, label) in _items)
                  Expanded(
                    child: _NavItem(
                      icon: icon,
                      label: label,
                      active: !inSettings && s.tab == tab,
                      onTap: () async {
                        // 명세서 등록 결과처럼 나가기 전에 물어볼 화면이 있으면 먼저 확인 ([계속 보기]면 그대로).
                        // 지금 보고 있는 탭을 다시 누른 것(위에 열린 화면 없음)은 나가는 게 아니라서 묻지 않음
                        final stay = tab == s.tab && !(MainShell.navKey.currentState?.canPop() ?? false);
                        if (!stay && !await LeaveGuard.confirm(toTab: tab)) return;
                        // 새 화면이 열려 있으면 닫고 탭으로 이동
                        MainShell.navKey.currentState?.popUntil((r) => r.isFirst);
                        s.setTab(tab);
                      },
                    ),
                  ),
                Expanded(
                  child: _NavItem(icon: 'settings', label: '설정', active: inSettings, onTap: _openSettings),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.blue : AppColors.navInactive;
    return Semantics(
      button: true,
      selected: active,
      label: '$label 화면',
      child: Material(
        color: active ? AppColors.navActiveBg : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(icon, size: 20, color: color),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'screens/auth_gate.dart';
import 'screens/chat_screen.dart';
import 'screens/home_screen.dart';
import 'screens/intake_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/stock_screen.dart';
import 'services/notify_service.dart';
import 'state/app_state.dart';
import 'theme/app_colors.dart';
import 'widgets/app_icon.dart';
import 'widgets/form_parts.dart' show ShellScope;
import 'widgets/today_weather.dart';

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
  /// 탭 위에 새 화면이 열려 있는지 (상단 바 표시용)
  final _innerOpen = ValueNotifier<bool>(false);
  late final _observer = _ShellObserver(_innerOpen);

  static const _pages = <Widget>[
    HomeScreen(),
    IntakeScreen(),
    StockScreen(),
    ChatScreen(),
  ];

  late final AppState _state = context.read<AppState>();

  @override
  void initState() {
    super.initState();
    _state.orderNotice.addListener(_showOrderNotice);
    NotifyService.init(); // 재고 부족 상단 알림 (처음 한 번 권한 요청)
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
    _state.orderNotice.removeListener(_showOrderNotice);
    _innerOpen.dispose();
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
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (!MainShell.goBack(s)) SystemNavigator.pop();
        },
        child: Scaffold(
          backgroundColor: AppColors.pageBg,
          body: SafeArea(
            bottom: false,
            child: ShellScope(
              child: Column(children: [
                _TopBar(innerOpen: _innerOpen),
                Expanded(
                  child: Navigator(
                    key: MainShell.navKey,
                    observers: [_observer],
                    onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => const _TabBody(pages: _pages)),
                  ),
                ),
              ]),
            ),
          ),
          bottomNavigationBar: const _BottomNav(),
        ),
      ),
    );
  }
}

/// 안쪽 Navigator에 화면이 쌓였는지 알려 줌
class _ShellObserver extends NavigatorObserver {
  _ShellObserver(this.open);
  final ValueNotifier<bool> open;

  void _update() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final nav = navigator;
        if (nav != null && nav.mounted) open.value = nav.canPop();
      });

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _update();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _update();
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _update();
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _update();
}

/// 상단 고정 바: [<] 뒤로 · [집] 홈. 홈 화면에서는 숨김
class _TopBar extends StatelessWidget {
  const _TopBar({required this.innerOpen});
  final ValueListenable<bool> innerOpen;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return ValueListenableBuilder<bool>(
      valueListenable: innerOpen,
      builder: (context, open, _) {
        if (s.tab == AppState.tabHome && !open) return const SizedBox.shrink();
        return Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 20), // 아래 화면 내용(왼쪽 20)과 줄 맞춤
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(children: [
            _BarButton(icon: Icons.arrow_back_ios_new_rounded, label: '뒤로', onTap: () => MainShell.goBack(s)),
            const SizedBox(width: 8), // 한 묶음으로 보이되 따로 눌리는 간격
            _BarButton(icon: Icons.home_rounded, label: '홈', bg: AppColors.redBg, fg: AppColors.red, onTap: () => MainShell.goHome(s)),
            const Spacer(),
            const TodayWeather(compact: true),
          ]),
        );
      },
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({required this.icon, required this.label, required this.onTap, this.bg = AppColors.iconBtnBg, this.fg = AppColors.ink});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: SizedBox(width: 40, height: 40, child: Icon(icon, size: 20, color: fg)),
          ),
        ),
      );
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

  static void _openSettings() {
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
                      onTap: () {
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

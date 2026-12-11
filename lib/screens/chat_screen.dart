import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/business.dart';
import '../services/llm_service.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'restock_screen.dart';

/// AI 재고 비서 (HTML의 chatbot())
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    LlmService.instance.init(); // Gemini 모델 자동 선택 (처음 한 번)
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(AppState s, String text) async {
    if (s.chatBusy || text.trim().isEmpty) return;
    _input.clear();
    final done = s.ask(text);
    _toBottom();
    await done;
    _toBottom();
  }

  // 새 답변이 보이도록 맨 아래로
  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final messages = s.chat;

    return SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ScreenTitle('AI 재고 비서'),
          const SizedBox(height: 12),
          const _ModelCard(),
          const SizedBox(height: 10),
          for (final m in messages) _Bubble(m),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _input,
                decoration: fieldDecoration(hint: '재고에 대해 질문하세요'),
                style: const TextStyle(fontSize: 13),
                textInputAction: TextInputAction.send,
                onSubmitted: (v) => _send(s, v),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 44,
              child: FilledButton(
                onPressed: s.chatBusy ? null : () => _send(s, _input.text),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.blue,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('전송', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);
  final ChatMessage m;

  @override
  Widget build(BuildContext context) => Align(
        alignment: m.fromUser ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.75),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: m.fromUser ? const Color(0xFFEAF1FF) : const Color(0xFFF1F5FA),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (!m.fromUser && m.source != null) ...[
              _SourceTag(m.source!),
              const SizedBox(height: 6),
            ],
            Text(m.text, style: TextStyle(fontSize: 12, height: 1.65, color: m.fromUser ? const Color(0xFF244B9F) : AppColors.ink)),
            if (!m.fromUser && m.detail != null && m.detail!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('매장 데이터', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.muted)),
                  const SizedBox(height: 4),
                  Text(m.detail!, style: const TextStyle(fontSize: 11.5, height: 1.55, color: AppColors.ink)),
                ]),
              ),
            ],
            if (m.action == 'proposal' && m.proposal != null) _ProposalButtons(m.proposal!),
            if (m.action == 'restock') ...[
              const SizedBox(height: 8),
              AppButton(
                label: '재입고 문자 만들기',
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RestockScreen(backLabel: 'AI 비서'))),
              ),
            ],
          ]),
        ),
      );
}

/// 답변 출처 표시: AI 답변 / 내 데이터 조회 / AI 미연결 / AI 답변 실패
class _SourceTag extends StatelessWidget {
  const _SourceTag(this.source);
  final String source;

  @override
  Widget build(BuildContext context) {
    final (label, type) = switch (source) {
      'ai' => ('🤖 AI 답변 · ${LlmService.modelName}', BadgeType.blue),
      'data' => ('내 데이터 조회', BadgeType.gray),
      'offline' => ('AI 미연결', BadgeType.red),
      'nodata' => ('데이터 없음', BadgeType.yellow),
      'unverified' => ('⚠ AI 답변 확인 실패', BadgeType.yellow),
      'offtopic' => ('재고 질문만 답해요', BadgeType.gray),
      _ => ('AI 답변 실패', BadgeType.red),
    };
    return AppBadge(label, type: type);
  }
}

/// 레시피·옵션 변경안: [적용] [취소] (적용 전에는 아무것도 바뀌지 않음)
class _ProposalButtons extends StatelessWidget {
  const _ProposalButtons(this.p);
  final ChatProposal p;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (p.applied != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: AppBadge(p.applied! ? '적용함' : '취소함', type: p.applied! ? BadgeType.green : BadgeType.gray),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        AppButton(label: '적용', onPressed: () => toast(context, s.applyProposal(p))),
        const SizedBox(width: 8),
        AppButton(label: '취소', secondary: true, onPressed: () => s.rejectProposal(p)),
      ]),
    );
  }
}

/// AI 모델 상태 카드 (Gemini 자동 선택 · 연결 상태 · 다시 연결)
class _ModelCard extends StatelessWidget {
  const _ModelCard();

  @override
  Widget build(BuildContext context) {
    final llm = LlmService.instance;
    return ListenableBuilder(
      listenable: llm,
      builder: (context, _) {
        final (badge, type) = switch (llm.status) {
          LlmStatus.checking => ('모델 고르는 중', BadgeType.gray),
          LlmStatus.ready => (llm.busy ? '답변 만드는 중' : 'AI 연결됨', BadgeType.green),
          LlmStatus.error => ('AI 미연결', BadgeType.red),
        };
        return AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Text('AI 모델 · ${LlmService.modelName}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              ),
              AppBadge(badge, type: type),
            ]),
            if (llm.status == LlmStatus.checking) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(minHeight: 4, borderRadius: BorderRadius.circular(2)),
            ],
            if (llm.errorMessage != null && llm.status != LlmStatus.checking) ...[
              const SizedBox(height: 6),
              Text(llm.errorMessage!, style: const TextStyle(fontSize: 11.5, color: AppColors.red, fontWeight: FontWeight.w700)),
            ],
            if (llm.status == LlmStatus.error) ...[
              const SizedBox(height: 10),
              AppButton(label: '다시 연결', secondary: true, full: true, dense: true, onPressed: llm.retry),
            ],
          ]),
        );
      },
    );
  }
}

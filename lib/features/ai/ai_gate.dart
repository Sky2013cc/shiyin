import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ai_service.dart';
import '../../state/providers.dart';
import 'ai_terms_page.dart';

/// 所有 AI 功能统一入口：必须先阅读并同意使用要求、注册本机密钥，才允许调用。
Future<bool> ensureAiReady(BuildContext context, WidgetRef ref) async {
  final ai = ref.read(aiServiceProvider);
  await ai.restore();

  AiTerms? terms;
  try {
    terms = await ai.fetchTerms();
  } catch (e) {
    // 已注册且密钥未失效时，条款接口暂时不可达不阻塞使用；
    // 密钥已失效则不能放行，否则每次调用都会 401。
    if (ai.hasKey && !ai.keyInvalid) return true;
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ai.keyInvalid
              ? '本地密钥已失效，请在网络恢复后重新注册密钥'
              : (e is AiException ? e.message : '无法连接 AI 服务，请稍后再试'),
        ),
      ),
    );
    return false;
  }

  if (ai.isReadyFor(terms.version)) return true;
  if (!context.mounted) return false;

  final ok = await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => AiTermsPage(initialTerms: terms),
    ),
  );
  return ok == true;
}

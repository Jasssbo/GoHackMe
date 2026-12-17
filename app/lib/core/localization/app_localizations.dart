import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppLanguage {
  en('en', 'ENGLISH', 'English'),
  es('es', 'SPANISH', 'Español'),
  ja('ja', 'JAPANESE', '日本語'),
  zh('zh', 'CHINESE', '中文');

  final String code;
  final String label;
  final String nativeName;
  const AppLanguage(this.code, this.label, this.nativeName);

  static AppLanguage fromCode(String code) {
    final normalized = code.trim().toLowerCase();
    return AppLanguage.values.firstWhere(
      (l) => l.code == normalized || l.label.toLowerCase() == normalized,
      orElse: () => AppLanguage.en,
    );
  }
}

class LocaleNotifier extends Notifier<AppLanguage> {
  @override
  AppLanguage build() => AppLanguage.en;

  void setLanguage(AppLanguage language) {
    state = language;
  }

  bool switchByCode(String code) {
    final lang = AppLanguage.fromCode(code);
    state = lang;
    return true;
  }
}

final localeProvider = NotifierProvider<LocaleNotifier, AppLanguage>(
  LocaleNotifier.new,
);

/// Lightweight localized string lookup helper.
class AppStrings {
  static final Map<AppLanguage, Map<String, String>> _translations = {
    AppLanguage.en: {
      'your_turn': 'YOUR_TURN.exe',
      'awaiting_signal': 'AWAITING_ENTITY_UPLINK',
      'entities': '// ENTITIES',
      'logs': '// LOGS',
      'attack_vector': '// ATTACK_VECTOR',
      'select_target': '> SELECT_TARGET',
      'say': 'SAY...',
      'pass': 'PASS',
      'save': 'SAVE',
      'undo': 'UNDO',
      'exit': 'EXIT',
      'lang_switched': 'LANGUAGE_SET :: ',
      'demo_task': '> TASK',
      'demo_execute': 'EXECUTE',
      'demo_prev': '< PREV',
      'auth_privacy_link': 'wonder what the Wired does with your data?',
      'demo_next': 'NEXT >',
      'demo_retry': 'RETRY',
      'demo_skip': 'SKIP',
      'demo_cleared': 'LAYER CLEARED — NEXT > when you are ready.',
      'demo_complete': 'the sandbox is closing. where do you go now?',
      'demo_play_bot': 'JACK INTO CLOSED_CIRCUIT',
      'demo_exit': 'JACK OUT',
      'signal_lost': 'SIGNAL LOST',
      'node_purged': 'PURGED',
      'signal_lost_a11y': 'Signal lost. Seconds left to reconnect:',
      'node_purged_a11y': 'Disconnected for good. Their nodes were released.',
      'austerity_msg_0': '* The board hums quietly in 1-bit stillness.',
      'austerity_msg_1':
          '* White tiles float over silent ink. Every connected stone remembers its path.',
      'austerity_msg_2':
          '* Crimson Torii gates watch the corners without judgment.',
      'austerity_msg_3':
          '* Pixel koi circle beneath the grid, awaiting your next placement.',
      'austerity_msg_4':
          '* Territory is carved in silence — one intersection at a time.',
      'austerity_msg_pass':
          '* A turn passes in silence. The monochrome void listens.',
      'austerity_msg_attack':
          '* Static ripples across the 1-bit void. Signal interference detected.',
      'austerity_msg_finished':
          '* The ink settles at last. Every territory stands revealed.',
    },
    AppLanguage.es: {
      'your_turn': 'TU_TURNO.exe',
      'awaiting_signal': 'ESPERANDO_SEÑAL_RED',
      'entities': '// ENTIDADES',
      'logs': '// REGISTROS',
      'attack_vector': '// VECTOR_DE_ATAQUE',
      'select_target': '> SELECCIONAR_OBJETIVO',
      'say': 'HABLAR...',
      'pass': 'PASAR',
      'save': 'GUARDAR',
      'undo': 'DESHACER',
      'exit': 'SALIR',
      'lang_switched': 'IDIOMA_ESTABLECIDO :: ',
      'demo_task': '> TAREA',
      'demo_execute': 'EJECUTAR',
      'demo_prev': '< ANT',
      'auth_privacy_link': '¿qué hace la Wired con tus datos?',
      'demo_next': 'SIG >',
      'demo_retry': 'REINTENTAR',
      'demo_skip': 'SALTAR',
      'demo_cleared': 'CAPA SUPERADA — SIG > cuando estés listo.',
      'demo_complete': 'el sandbox se cierra. ¿adónde vas ahora?',
      'demo_play_bot': 'ENTRAR EN CLOSED_CIRCUIT',
      'demo_exit': 'DESCONECTAR',
      'signal_lost': 'SEÑAL PERDIDA',
      'node_purged': 'PURGADO',
      'signal_lost_a11y': 'Señal perdida. Segundos para reconectar:',
      'node_purged_a11y': 'Desconectado definitivamente. Sus nodos quedaron libres.',
      'austerity_msg_0':
          '* El tablero zumba suavemente en una quietud de 1 bit.',
      'austerity_msg_1':
          '* Losas blancas flotan sobre tinta silenciosa. Cada piedra conectada recuerda su camino.',
      'austerity_msg_2':
          '* Las puertas Torii carmesí observan las esquinas sin juzgar.',
      'austerity_msg_3':
          '* Peces koi de píxeles giran bajo la cuadrícula, esperando tu próxima jugada.',
      'austerity_msg_4':
          '* El territorio se talla en silencio — una intersección a la vez.',
      'austerity_msg_pass':
          '* Un turno pasa en silencio. El vacío monocromo escucha.',
      'austerity_msg_attack':
          '* Ondas de estática cruzan el vacío de 1 bit. Interferencia detectada.',
      'austerity_msg_finished':
          '* La tinta se asienta al fin. Todo territorio queda revelado.',
    },
    AppLanguage.ja: {
      'your_turn': 'アナタノターン.exe',
      'awaiting_signal': 'シグナルタイキチュウ',
      'entities': '// エンティティ',
      'logs': '// ログ',
      'attack_vector': '// アタックベクトル',
      'select_target': '> ターゲットセンタク',
      'say': 'チャット...',
      'pass': 'パス',
      'save': 'セーブ',
      'undo': 'アンドゥ',
      'exit': 'シュウリョウ',
      'lang_switched': 'ゲンゴセッテイ :: ',
      'demo_task': '> タスク',
      'demo_execute': 'ジッコウ',
      'demo_prev': '< モドル',
      'auth_privacy_link': 'ワイヤードはあなたのデータをどうする？',
      'demo_next': 'ツギヘ >',
      'demo_retry': 'リトライ',
      'demo_skip': 'スキップ',
      'demo_cleared': 'レイヤー クリア — ジュンビガデキタラ ツギヘ >',
      'demo_complete': 'サンドボックスガ トジル。ツギハ ドコヘ？',
      'demo_play_bot': 'CLOSED_CIRCUIT ヘ ジャックイン',
      'demo_exit': 'ジャックアウト',
      'signal_lost': '信号喪失',
      'node_purged': '消去済み',
      'signal_lost_a11y': '信号喪失。再接続までの残り秒数:',
      'node_purged_a11y': '完全に切断されました。ノードは解放されました。',
      'austerity_msg_0': '* 盤面は1ビットの静寂の中で静かに鳴っている。',
      'austerity_msg_1':
          '* 白い石畳が静かな墨の上に浮かぶ。繋がった石はその道を覚えている。',
      'austerity_msg_2': '* 真紅の鳥居が裁くことなく四隅を見守っている。',
      'austerity_msg_3': '* ピクセルの鯉が格子の下を巡り、次の一手を待っている。',
      'austerity_msg_4': '* 陣地は静寂の中で刻まれる——交点ひとつずつ。',
      'austerity_msg_pass': '* 一手が静かに見送られた。モノクロの虚空が耳を澄ます。',
      'austerity_msg_attack': '* 1ビットの虚空にノイズが波紋を広げる。信号干渉を検知。',
      'austerity_msg_finished': '* ついに墨が静まり返り、すべての陣地が明らかになった。',
    },
    AppLanguage.zh: {
      'your_turn': '你的回合.exe',
      'awaiting_signal': '等待信号连接',
      'entities': '// 实体节点',
      'logs': '// 终端日志',
      'attack_vector': '// 攻击载荷',
      'select_target': '> 选择目标节点',
      'say': '发送...',
      'pass': '跳过',
      'save': '保存',
      'undo': '撤销',
      'exit': '退出',
      'lang_switched': '语言设置 :: ',
      'demo_task': '> 任务',
      'demo_execute': '执行',
      'demo_prev': '< 上一步',
      'auth_privacy_link': '想知道 Wired 如何处理你的数据？',
      'demo_next': '下一步 >',
      'demo_retry': '重试',
      'demo_skip': '跳过',
      'demo_cleared': '层级已通过 — 准备好后按 下一步 >',
      'demo_complete': '沙盒即将关闭。你要去哪里？',
      'demo_play_bot': '接入 CLOSED_CIRCUIT',
      'demo_exit': '断开连接',
      'signal_lost': '信号丢失',
      'node_purged': '已清除',
      'signal_lost_a11y': '信号丢失。剩余重连秒数:',
      'node_purged_a11y': '已永久断开。其节点已被释放。',
      'austerity_msg_0': '* 棋盘在 1 比特的寂静中低声嗡鸣。',
      'austerity_msg_1': '* 白砖浮于无声墨池之上，每一颗相连的棋子都铭记着来路。',
      'austerity_msg_2': '* 绯红鸟居静静守望着角落，不作评判。',
      'austerity_msg_3': '* 像素锦鲤在棋格下巡游，静候你的下一手落子。',
      'austerity_msg_4': '* 领地在静默中雕琢——一次一个交点。',
      'austerity_msg_pass': '* 一手在沉默中跳过，单色虚空静静倾听。',
      'austerity_msg_attack': '* 静电波纹掠过 1 比特虚空，检测到信号干扰。',
      'austerity_msg_finished': '* 墨池终于归于平静，所有领地皆已显现。',
    },
  };

  static const List<String> austerityAmbientKeys = [
    'austerity_msg_0',
    'austerity_msg_1',
    'austerity_msg_2',
    'austerity_msg_3',
    'austerity_msg_4',
  ];

  static String austerityCapture(AppLanguage lang, String playerName, int count) {
    switch (lang) {
      case AppLanguage.en:
        return '* $playerName claimed $count stone${count == 1 ? '' : 's'}. The ink pond ripples without judgment.';
      case AppLanguage.es:
        return '* $playerName capturó $count piedra${count == 1 ? '' : 's'}. El estanque de tinta ondula sin juzgar.';
      case AppLanguage.ja:
        return '* $playerName が石を $count 個取った。墨の池は何も語らず波紋を広げる。';
      case AppLanguage.zh:
        return '* $playerName 提走了 $count 颗棋子。墨池泛起涟漪，不作评判。';
    }
  }

  static String tr(AppLanguage lang, String key) {
    return _translations[lang]?[key] ?? _translations[AppLanguage.en]?[key] ?? key;
  }
}

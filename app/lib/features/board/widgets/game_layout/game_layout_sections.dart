part of '../game_layout.dart';

extension _GameLayoutSections on _GameLayoutState {
  List<Widget> _buildBanners(bool isMyTurn) {
    final isPicking = _pendingPositionAttack != null;
    return [
      if (isPicking)
        Container(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
          decoration: const BoxDecoration(
            color: XpLunaColors.surfaceBeige,
            border: Border(
              bottom: BorderSide(color: XpLunaColors.panelBorder, width: 1),
            ),
          ),
          child: XpPixelFrame(
            pixelSize: 2.0,
            backgroundColor: XpLunaColors.infoYellow,
            borderColor: XpLunaColors.sunkenBorder,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '>> ${_pendingPositionAttack!.type.name.toUpperCase()}  ·  TAP_TARGET_NODE',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: XpLunaColors.textPrimary,
                      fontSize: 9,
                      letterSpacing: 0.6,
                      fontWeight: FontWeight.bold,
                      fontFamily: XpLunaColors.xpTitleFontFamily,
                      fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
                    ),
                  ),
                ),
                XpButton(
                  label: '[ABORT]',
                  variant: XpButtonVariant.red,
                  onTap: _cancelPendingPositionAttack,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  fontSize: 8.5,
                ),
              ],
            ),
          ),
        ),
      if (widget.state.phase == GamePhase.hijackedVictimPlacement && isMyTurn)
        Container(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
          decoration: const BoxDecoration(
            color: XpLunaColors.surfaceBeige,
            border: Border(
              bottom: BorderSide(color: XpLunaColors.panelBorder, width: 1),
            ),
          ),
          child: const XpPixelFrame(
            pixelSize: 2.0,
            backgroundColor: Colors.white,
            borderColor: XpLunaColors.closeRedBorder,
            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Text(
              '>> BACKDOOR  ·  HIJACK_ACTIVE  ·  TAP TO PLACE ENEMY NODE',
              style: TextStyle(
                color: XpLunaColors.closeRedBorder,
                fontSize: 9,
                letterSpacing: 0.6,
                fontWeight: FontWeight.bold,
                fontFamily: XpLunaColors.xpTitleFontFamily,
                fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
              ),
            ),
          ),
        ),
      if (_isUnderTimebomb)
        Container(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
          decoration: const BoxDecoration(
            color: XpLunaColors.surfaceBeige,
            border: Border(
              bottom: BorderSide(color: XpLunaColors.closeRed, width: 1.5),
            ),
          ),
          child: XpPixelFrame(
            pixelSize: 2.0,
            backgroundColor: XpLunaColors.infoYellow,
            borderColor: XpLunaColors.closeRedBorder,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '>> PSYCHE  ·  ACT_OR_SKIP',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: XpLunaColors.closeRedBorder,
                      fontSize: 9,
                      letterSpacing: 0.6,
                      fontWeight: FontWeight.bold,
                      fontFamily: XpLunaColors.xpTitleFontFamily,
                      fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
                    ),
                  ),
                ),
                XpProgressBar(
                  value: (_timebombSecondsLeft / 5).clamp(0.0, 1.0),
                  variant: XpProgressVariant.red,
                  width: 72,
                  height: 11,
                  chunkWidth: 6,
                  chunkGap: 2,
                  semanticsLabel: 'Psyche timebomb countdown',
                ),
                const SizedBox(width: 6),
                Text(
                  '[$_timebombSecondsLeft]',
                  style: const TextStyle(
                    color: XpLunaColors.closeRedBorder,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    fontFamily: XpLunaColors.xpFontFamily,
                    fontFamilyFallback: XpLunaColors.xpFontFallback,
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }

  Widget _buildAttackPanel(bool inAttack, bool isPicking) {
    final lang = ref.watch(localeProvider);
    final graphics = ref.watch(graphicsSettingsProvider);
    final worldColors =
        _worldPlayerColors(WorldMapRegistry.forStyle(graphics.worldStyle));
    final localSubnets = widget.state.subnetsOf(widget.localPlayerId);
    return Container(
      color: XpLunaColors.surfaceBeige,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (inAttack && !isPicking) ...[
            PanelHeader(AppStrings.tr(lang, 'attack_vector')),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 5, 6, 2),
              child: Row(
                children: [
                  Text(
                    'SN: $localSubnets/10',
                    style: const TextStyle(
                      color: XpLunaColors.headerText,
                      fontSize: 8.5,
                      fontWeight: FontWeight.bold,
                      fontFamily: XpLunaColors.xpFontFamily,
                      fontFamilyFallback: XpLunaColors.xpFontFallback,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: XpProgressBar(
                      value: (localSubnets / 10).clamp(0.0, 1.0),
                      variant: XpProgressVariant.green,
                      height: 11,
                      chunkWidth: 6,
                      chunkGap: 2,
                      semanticsLabel: 'Subnet charge',
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                child: AttackDeckWidget(
                  subnets: localSubnets,
                  players: widget.state.players,
                  localPlayerId: widget.localPlayerId,
                  onAttack: _handleAttack,
                  onPickPosition: _onPickPosition,
                  playerColors: worldColors,
                ),
              ),
            ),
          ] else ...[
            const PanelHeader('// LAYER_STATUS'),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: XpLunaColors.sunkenBorder),
                ),
                child: Text(
                  widget.state.phase == GamePhase.attack
                      ? (widget.state.currentPlayerId == widget.localPlayerId
                          ? '> ${AppStrings.tr(lang, 'your_turn')}'
                          : '> ${AppStrings.tr(lang, 'awaiting_signal')}')
                      : '> LAYER::${widget.state.phase.name.toUpperCase()}',
                  style: const TextStyle(
                    color: XpLunaColors.headerText,
                    fontSize: 9.5,
                    letterSpacing: 0.4,
                    fontWeight: FontWeight.bold,
                    fontFamily: XpLunaColors.xpTitleFontFamily,
                    fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
                  ),
                ),
              ),
            ),
            if (widget.state.phase == GamePhase.attack &&
                widget.state.currentPlayerId != widget.localPlayerId)
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 2, 8, 6),
                child: Text(
                  '> Tip: Open ATTACK_CODEX in the top bar to inspect payload specs while waiting.',
                  style: TextStyle(
                    color: XpLunaColors.textMuted,
                    fontSize: 8.5,
                    letterSpacing: 0.2,
                    fontFamily: XpLunaColors.xpFontFamily,
                    fontFamilyFallback: XpLunaColors.xpFontFallback,
                  ),
                ),
              ),
            const Spacer(),
          ],
        ],
      ),
    );
  }

  Widget _buildTerminalHud({bool fillWidth = false}) {
    final graphics = ref.watch(graphicsSettingsProvider);
    final worldColors =
        _worldPlayerColors(WorldMapRegistry.forStyle(graphics.worldStyle));
    final provider = widget.logLinesProvider;
    final mutedProvider = widget.chatMutedProvider;
    if (provider != null) {
      return Consumer(
        builder: (context, ref, _) => TerminalHudWidget(
          state: widget.state,
          localPlayerId: widget.localPlayerId,
          logLines: ref.watch(provider),
          onChatSend: widget.onChatSend,
          isChatMuted: mutedProvider != null ? ref.watch(mutedProvider) : false,
          onToggleChatMute: widget.onToggleChatMute,
          onBlockSender: widget.onBlockSender,
          onReportSender: widget.onReportSender,
          playerColors: worldColors,
          fillWidth: fillWidth,
        ),
      );
    }
    return TerminalHudWidget(
      state: widget.state,
      localPlayerId: widget.localPlayerId,
      logLines: widget.logLines,
      onChatSend: widget.onChatSend,
      onToggleChatMute: widget.onToggleChatMute,
      onBlockSender: widget.onBlockSender,
      onReportSender: widget.onReportSender,
      playerColors: worldColors,
      fillWidth: fillWidth,
    );
  }

  Widget _buildPortraitBody(bool isMyTurn, bool inAttack, bool isPicking) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._buildBanners(isMyTurn),
        Expanded(flex: 3, child: _buildBoardWidget(isMyTurn)),
        const PanelDivider(),
        Expanded(
          flex: 2,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: RepaintBoundary(
                  child: _buildAttackPanel(inAttack, isPicking),
                ),
              ),
              Container(width: 1.5, color: XpLunaColors.panelBorder),
              RepaintBoundary(
                child: _buildTerminalHud(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLandscapeBody(bool isMyTurn, bool inAttack, bool isPicking) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._buildBanners(isMyTurn),
              Expanded(child: _buildBoardWidget(isMyTurn)),
            ],
          ),
        ),
        Container(width: 1.5, color: XpLunaColors.panelBorder),
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 3,
                child: RepaintBoundary(
                  child: _buildAttackPanel(inAttack, isPicking),
                ),
              ),
              const PanelDivider(),
              Expanded(
                flex: 2,
                child: RepaintBoundary(
                  child: _buildTerminalHud(fillWidth: true),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Wallet history list UI: server-reported entries with kind icons,
/// signed coin/gem deltas, pending badge, gain/spend filter chips, an
/// empty state, and an optional load-more callback. Display only —
/// entries are never created or altered on the device.
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'shop_models.dart';
import 'shop_widgets.dart';

class WalletHistoryList extends StatefulWidget {
  const WalletHistoryList({
    super.key,
    required this.entries,
    this.hasMore = false,
    this.loadingMore = false,
    this.onLoadMore,
    this.shrinkWrap = true,
  });

  /// Entries in display order (host sorts, typically newest first).
  final List<WalletEntry> entries;
  final bool hasMore;
  final bool loadingMore;
  final VoidCallback? onLoadMore;

  /// True when embedded in the shop scroll view; false for a full page.
  final bool shrinkWrap;

  @override
  State<WalletHistoryList> createState() => _WalletHistoryListState();
}

class _WalletHistoryListState extends State<WalletHistoryList> {
  WalletHistoryFilter _filter = WalletHistoryFilter.all;

  @override
  Widget build(BuildContext context) {
    final visible =
        widget.entries.where(_filter.accepts).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final filter in WalletHistoryFilter.values)
              ChoiceChip(
                key: ValueKey('shop-history-filter-${filter.name}'),
                label: Text(filter.labelAr),
                selected: _filter == filter,
                onSelected: (_) => setState(() => _filter = filter),
                selectedColor: PQColors.gold,
                backgroundColor: PQColors.surface,
                labelStyle: TextStyle(
                  color: _filter == filter
                      ? PQColors.background
                      : PQColors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
        const SizedBox(height: PQSpace.x3),
        if (visible.isEmpty)
          const _EmptyHistory()
        else if (widget.shrinkWrap)
          _historyList(visible)
        else
          Expanded(child: _historyList(visible)),

        if (widget.hasMore && widget.onLoadMore != null) ...[
          const SizedBox(height: PQSpace.x3),
          OutlinedButton(
            key: const ValueKey('shop-history-load-more'),
            onPressed: widget.loadingMore ? null : widget.onLoadMore,
            child: widget.loadingMore
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('عرض المزيد'),
          ),
        ],
      ],
    );
  }

  Widget _historyList(List<WalletEntry> visible) {
    return ListView.separated(
      shrinkWrap: widget.shrinkWrap,
      primary: false,
      physics:
          widget.shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      itemCount: visible.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) =>
          WalletHistoryTile(entry: visible[index]),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(PQSpace.x5),
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(PQRadii.card),
      ),
      child: const Column(
        children: [
          Icon(Icons.receipt_long_rounded, size: 44, color: PQColors.muted),
          SizedBox(height: PQSpace.x2),
          Text('لا توجد حركات بعد',
              style: TextStyle(
                  fontWeight: FontWeight.bold, color: PQColors.white)),
          SizedBox(height: 4),
          Text('ستظهر هنا مشترياتك ومكافآتك أولًا بأول.',
              textAlign: TextAlign.center,
              style: TextStyle(color: PQColors.muted)),
        ],
      ),
    );
  }
}

class WalletHistoryTile extends StatelessWidget {
  const WalletHistoryTile({super.key, required this.entry});
  final WalletEntry entry;

  IconData get _icon => switch (entry.kind) {
        WalletEntryKind.purchase => Icons.shopping_bag_rounded,
        WalletEntryKind.reward => Icons.card_giftcard_rounded,
        WalletEntryKind.mission => Icons.flag_rounded,
        WalletEntryKind.wheel => Icons.casino_rounded,
        WalletEntryKind.piggyBank => Icons.savings_rounded,
        WalletEntryKind.refund => Icons.undo_rounded,
        WalletEntryKind.adjustment => Icons.tune_rounded,
      };

  String _deltaLabel(int delta, ShopCurrency currency) =>
      '${delta > 0 ? '+' : ''}$delta ${currency.pluralAr}';

  @override
  Widget build(BuildContext context) {
    final gain = entry.isGain;
    return Container(
      decoration: BoxDecoration(
        color: PQColors.surface,
        borderRadius: BorderRadius.circular(PQRadii.card),
      ),
      padding: const EdgeInsets.symmetric(
          horizontal: PQSpace.x3, vertical: PQSpace.x2),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: PQColors.background,
            child: Icon(_icon,
                color: gain ? PQColors.success : PQColors.gold, size: 22),
          ),
          const SizedBox(width: PQSpace.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(entry.titleAr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: PQColors.white)),
                    ),
                    if (entry.pending) ...[
                      const SizedBox(width: 6),
                      const Icon(Icons.hourglass_top_rounded,
                          size: 14, color: PQColors.gold),
                      const Text(' قيد التأكيد',
                          style: TextStyle(
                              color: PQColors.gold, fontSize: 12)),
                    ],
                  ],
                ),
                Text(
                  entry.subtitleAr ??
                      '${entry.kind.labelAr} • ${walletDateLabelAr(entry.createdAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(color: PQColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: PQSpace.x2),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (entry.deltaCoins != 0)
                _DeltaText(
                  label: _deltaLabel(entry.deltaCoins, ShopCurrency.coins),
                  positive: entry.deltaCoins > 0,
                ),
              if (entry.deltaGems != 0)
                _DeltaText(
                  label: _deltaLabel(entry.deltaGems, ShopCurrency.gems),
                  positive: entry.deltaGems > 0,
                ),
              if (entry.deltaCoins == 0 && entry.deltaGems == 0)
                const Text('—',
                    style: TextStyle(color: PQColors.muted)),
            ],
          ),
        ],
      ),
    );
  }
}

class _DeltaText extends StatelessWidget {
  const _DeltaText({required this.label, required this.positive});
  final String label;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      textDirection: TextDirection.ltr,
      style: TextStyle(
        fontWeight: FontWeight.bold,
        color: positive ? PQColors.success : PQColors.danger,
      ),
    );
  }
}

/// Compact Arabic date label, e.g. "29/12/2026 • 19:05". Uses the
/// entry's local time as supplied by the host.
String walletDateLabelAr(DateTime time) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(time.day)}/${two(time.month)}/${time.year} • '
      '${two(time.hour)}:${two(time.minute)}';
}

/// Balance header chips (coins + gems) with optional "+" actions.
class WalletBalanceBar extends StatelessWidget {
  const WalletBalanceBar({
    super.key,
    required this.balanceCoins,
    required this.balanceGems,
    this.onAddCoins,
    this.onAddGems,
    this.secondCurrency = ShopCurrency.gems,
  });

  final int balanceCoins;
  final int balanceGems;
  final VoidCallback? onAddCoins;
  final VoidCallback? onAddGems;

  /// The live economy's second balance is hints, not gems (docs/33).
  final ShopCurrency secondCurrency;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _BalanceChip(
            currency: ShopCurrency.coins,
            amount: balanceCoins,
            onAdd: onAddCoins,
          ),
        ),
        const SizedBox(width: PQSpace.x2),
        Expanded(
          child: _BalanceChip(
            currency: secondCurrency,
            amount: balanceGems,
            onAdd: onAddGems,
          ),
        ),
      ],
    );
  }
}

class _BalanceChip extends StatelessWidget {
  const _BalanceChip({
    required this.currency,
    required this.amount,
    this.onAdd,
  });
  final ShopCurrency currency;
  final int amount;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'رصيد ${currency.pluralAr}: $amount',
      child: Container(
        constraints: const BoxConstraints(minHeight: PQSpace.minTouch),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: PQColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: PQColors.primary),
        ),
        child: Row(
          children: [
            CurrencyIcon(currency: currency),
            const SizedBox(width: 6),
            Expanded(
              child: Text('$amount',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: PQColors.white)),
            ),
            if (onAdd != null)
              IconButton(
                key: ValueKey('shop-balance-add-${currency.name}'),
                onPressed: onAdd,
                icon: const Icon(Icons.add_circle_rounded,
                    color: PQColors.success),
                tooltip: 'المزيد من ${currency.pluralAr}',
                constraints:
                    const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
          ],
        ),
      ),
    );
  }
}

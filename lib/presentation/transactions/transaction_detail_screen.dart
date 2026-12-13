import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/category_icons.dart';
import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../data/database/app_database.dart' as db;
import '../../domain/entities/account.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/split_iou.dart';
import '../../domain/entities/tag.dart';
import '../../domain/entities/transaction_record.dart';
import '../splits/split_management_screen.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';
import 'add_transaction_screen.dart';

class TransactionDetailScreen extends ConsumerWidget {
  const TransactionDetailScreen({super.key, required this.transaction});

  final TransactionRecord transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.vaultaColors;
    final repo = ref.read(walletRepositoryProvider);
    final accounts =
        ref.watch(accountsStreamProvider).value ?? const <Account>[];
    final categories =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final allTags = ref.watch(tagsStreamProvider).value ?? const <TagEntity>[];
    final txTagMap =
        ref.watch(transactionTagIdsStreamProvider).value ??
            const <String, List<String>>{};
    final allSplits =
        ref.watch(splitIousStreamProvider).value ?? const <SplitIou>[];
    final txSplits =
        allSplits.where((s) => s.transactionId == transaction.id).toList();

    final account =
        accounts.where((a) => a.id == transaction.accountId).firstOrNull;
    final destAccount = transaction.destinationAccountId == null
        ? null
        : accounts
            .where((a) => a.id == transaction.destinationAccountId)
            .firstOrNull;
    final category = transaction.categoryId == null
        ? null
        : categories.where((c) => c.id == transaction.categoryId).firstOrNull;
    final tagIds = txTagMap[transaction.id] ?? const <String>[];
    final txTags = allTags.where((t) => tagIds.contains(t.id)).toList();

    final isExpense = transaction.type == TransactionType.expense;
    final isIncome = transaction.type == TransactionType.income;
    final accent = isIncome
        ? colors.income
        : (isExpense ? colors.expense : colors.transfer);
    final signPrefix = isIncome ? '+' : (isExpense ? '-' : '');
    final catColor = category != null ? Color(category.color) : accent;
    final headerIcon = category != null
        ? categoryIconFor(category.icon)
        : (transaction.type == TransactionType.transfer ||
                transaction.type == TransactionType.creditCardSettlement
            ? Icons.swap_horiz_rounded
            : Icons.receipt_long_rounded);

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Transaction Details'),
          actions: [
            IconButton(
              tooltip: 'Delete',
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete Transaction?'),
                    content: const Text(
                      'This will remove the transaction and update account balances.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await repo.softDeleteTransaction(transaction.id);
                  if (context.mounted) {
                    Navigator.pop(context);
                    VaultaToast.show(
                      context,
                      'Transaction deleted',
                      tone: VaultaToastTone.info,
                      actionLabel: 'Undo',
                      onAction: () => repo.restoreTransaction(transaction.id),
                    );
                  }
                }
              },
              icon: Icon(Icons.delete_outline_rounded, color: colors.expense),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            // 1. Hero Receipt Card
            GlassCard(
              elevated: true,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Column(
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: catColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(headerIcon, color: catColor, size: 28),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                    child: Text(
                      transaction.type.name.toUpperCase(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '$signPrefix${Money.format(transaction.amountMinor)}',
                    style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                  ),
                  if (transaction.description?.isNotEmpty == true) ...[
                    const SizedBox(height: 6),
                    Text(
                      transaction.description!,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        size: 14,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        DateFormat('dd MMM yyyy • hh:mm a')
                            .format(transaction.transactionAt),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 2. Metadata Details Card
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  _DetailRow(
                    icon: Icons.account_balance_wallet_outlined,
                    iconColor: colors.primaryAccent,
                    label: destAccount != null ? 'Transfer Route' : 'Wallet',
                    value: destAccount != null
                        ? '${account?.name ?? 'Wallet'} → ${destAccount.name}'
                        : (account?.name ?? 'Unknown Wallet'),
                  ),
                  if (category != null) ...[
                    const Divider(height: 1),
                    _DetailRow(
                      icon: categoryIconFor(category.icon),
                      iconColor: catColor,
                      label: 'Category',
                      value: category.name,
                    ),
                  ],
                  if (transaction.paymentMethod?.isNotEmpty == true) ...[
                    const Divider(height: 1),
                    _DetailRow(
                      icon: Icons.payments_outlined,
                      iconColor: colors.transfer,
                      label: 'Payment Method',
                      value: transaction.paymentMethod!,
                    ),
                  ],
                  if (transaction.locationText?.isNotEmpty == true) ...[
                    const Divider(height: 1),
                    _DetailRow(
                      icon: Icons.location_on_outlined,
                      iconColor: colors.income,
                      label: 'Location',
                      value: transaction.locationText!,
                    ),
                  ],
                  if (transaction.notes?.isNotEmpty == true) ...[
                    const Divider(height: 1),
                    _DetailRow(
                      icon: Icons.notes_rounded,
                      iconColor: colors.textSecondary,
                      label: 'Notes',
                      value: transaction.notes!,
                    ),
                  ],
                ],
              ),
            ),

            if (txSplits.isNotEmpty) ...[
              const SizedBox(height: 12),
              Builder(
                builder: (context) {
                  final totalOwed =
                      txSplits.fold<int>(0, (s, i) => s + i.owedMinor);
                  final yourShare =
                      (transaction.amountMinor - totalOwed).clamp(0, transaction.amountMinor);
                  final pendingOwed = txSplits
                      .where((i) => !i.isSettled)
                      .fold<int>(0, (s, i) => s + i.owedMinor);
                  return GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.call_split_rounded,
                              size: 18,
                              color: colors.income,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Split Expense (${txSplits.length} ${txSplits.length == 1 ? 'person' : 'people'})',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            TextButton(
                              onPressed: () => Navigator.of(context).push(
                                VaultaPageRoute(
                                  builder: (_) => const SplitManagementScreen(),
                                ),
                              ),
                              child: const Text('Manage Splits'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Your share: ${Money.format(yourShare, trimTrailingZeroDecimals: true)} • Still owed: ${Money.format(pendingOwed, trimTrailingZeroDecimals: true)}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        const SizedBox(height: 10),
                        for (final iou in txSplits) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Icon(
                                  iou.isSettled
                                      ? Icons.check_circle_rounded
                                      : Icons.schedule_rounded,
                                  size: 15,
                                  color: iou.isSettled
                                      ? colors.income
                                      : colors.warning,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    iou.counterparty?.trim().isNotEmpty == true
                                        ? iou.counterparty!.trim()
                                        : 'Friend',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                Text(
                                  Money.format(
                                    iou.owedMinor,
                                    trimTrailingZeroDecimals: true,
                                  ),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: iou.isSettled
                                        ? colors.textSecondary
                                        : colors.income,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  iou.isSettled ? 'Settled' : 'Pending',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: iou.isSettled
                                        ? colors.textSecondary
                                        : colors.warning,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ],

            if (txTags.isNotEmpty) ...[
              const SizedBox(height: 12),
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Labels & Tags',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.textSecondary,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final tag in txTags)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Color(tag.color).withValues(alpha: 0.14),
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                            child: Text(
                              '#${tag.name}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(tag.color),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),
            FutureBuilder<List<db.Attachment>>(
              future: repo.getAttachmentsForTransaction(transaction.id),
              builder: (ctx, snap) {
                final attachments = snap.data ?? const <db.Attachment>[];
                if (attachments.isEmpty) return const SizedBox.shrink();
                return GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bills & Receipts (${attachments.length})',
                        style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 10),
                      for (final att in attachments)
                        _ReceiptAttachmentView(
                          relativePath: att.localPath,
                          onOpenLightbox: _showReceiptLightbox,
                        ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 18),

            // 3. Bottom Action Buttons
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                    ),
                    onPressed: () => _handleDuplicate(context, ref),
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Duplicate'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.primaryAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                    ),
                    onPressed: () async {
                      final tags = await repo.getTagIdsForTransaction(
                        transaction.id,
                      );
                      if (!context.mounted) return;
                      await Navigator.of(context).pushReplacement(
                        VaultaPageRoute(
                          builder: (_) => AddTransactionScreen(
                            existingTransaction: transaction,
                            existingTagIds: tags,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.edit_rounded, size: 18),
                    label: const Text('Edit'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleDuplicate(BuildContext context, WidgetRef ref) async {
    if (transaction.type == TransactionType.adjustment) {
      VaultaToast.warning(
        context,
        'Balance adjustments cannot be duplicated.',
      );
      return;
    }

    final accounts = ref.read(accountsStreamProvider).value ?? const [];
    final srcAccount =
        accounts.where((a) => a.id == transaction.accountId).firstOrNull;
    if (srcAccount == null || srcAccount.isArchived) {
      VaultaToast.warning(
        context,
        'Cannot duplicate: source wallet is archived or missing.',
      );
      return;
    }
    if (transaction.destinationAccountId != null) {
      final dstAccount = accounts
          .where((a) => a.id == transaction.destinationAccountId)
          .firstOrNull;
      if (dstAccount == null || dstAccount.isArchived) {
        VaultaToast.warning(
          context,
          'Cannot duplicate: destination wallet is archived or missing.',
        );
        return;
      }
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Duplicate Transaction?'),
        content: Text(
          'Create a copy of this ${transaction.type.name} (${Money.format(transaction.amountMinor)}) dated today?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Duplicate'),
          ),
        ],
      ),
    );
    if (confirm != true || !context.mounted) return;

    await ref.read(walletRepositoryProvider).duplicateTransaction(transaction.id);
    if (context.mounted) {
      VaultaToast.success(context, 'Transaction duplicated for today');
    }
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

void _showReceiptLightbox(BuildContext context, File file) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.center,
          children: [
            InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.file(file, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(dCtx),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
}

class _ReceiptAttachmentView extends ConsumerStatefulWidget {
  const _ReceiptAttachmentView({
    required this.relativePath,
    required this.onOpenLightbox,
  });

  final String relativePath;
  final void Function(BuildContext context, File file) onOpenLightbox;

  @override
  ConsumerState<_ReceiptAttachmentView> createState() =>
      _ReceiptAttachmentViewState();
}

class _ReceiptAttachmentViewState
    extends ConsumerState<_ReceiptAttachmentView> {
  late Future<File?> _fileFuture;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final uid = ref.read(cloudAuthServiceProvider).currentUser?.uid;
    _fileFuture = ref
        .read(receiptStorageProvider)
        .resolveOrDownloadReceiptFile(widget.relativePath, uid: uid);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return FutureBuilder<File?>(
      future: _fileFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return Container(
            height: 190,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: colors.textSecondary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: colors.primaryAccent,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Loading receipt...',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
          );
        }

        final file = snap.data;
        if (file == null) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: colors.textSecondary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.cloud_off_rounded,
                  size: 18,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Unable to load receipt',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(_load),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: GestureDetector(
            onTap: () => widget.onOpenLightbox(context, file),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.file(
                file,
                height: 190,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
          ),
        );
      },
    );
  }
}


import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../ml/item_classifier.dart';
import '../ml/suggested_category.dart';
import '../theme/app_colors.dart';
import '../widgets/app_widgets.dart';
import '../widgets/receipt_photo_preview.dart';
import '../models/models.dart';
import '../models/receipt_model.dart' as db;
import '../providers/receipt_provider.dart';
import '../theme/theme_controller.dart';

/// Screen 4 - Review Transaction.
///
/// Edits an already-saved receipt: the item list, quantities, prices and
/// categories can be corrected before writing them back to SQLite.
class ReviewTransactionScreen extends StatefulWidget {
  const ReviewTransactionScreen({
    super.key,
    required this.receipt,
    required this.categoryName,
  });

  /// Receipt being edited.
  final db.Receipt receipt;

  /// Maps a stored `categoryId` to a category name; it comes from
  /// [ReceiptProvider] so the names match the rest of the app.
  final String Function(int categoryId) categoryName;

  @override
  State<ReviewTransactionScreen> createState() => _ReviewTransactionScreenState();
}

class _ReviewTransactionScreenState extends State<ReviewTransactionScreen> {
  /// Store name, editable by the user.
  late String _store;

  late final DateTime _date;
  late List<TransactionItem> _items;

  /// Total printed on the receipt (`TOTAL : 33,900`).
  ///
  /// This is authoritative: the sum of the items can legitimately differ
  /// because of receipt-level discounts, deposits or rounding. Recomputing the
  /// total from items silently turns a typo into a wrong amount.
  late final int _receiptTotal;

  /// Whether the receipt photo is shown at full height on the review screen.
  ///
  /// It can be collapsed to a slim strip when the user wants the item list
  /// closer to the top.
  bool _photoExpanded = true;

  @override
  void initState() {
    super.initState();
    _initFromReceipt(widget.receipt);
  }

  /// Loads an already-saved receipt for editing.
  void _initFromReceipt(db.Receipt receipt) {
    _store = receipt.storeName;
    _date = receipt.transactionDate;
    _receiptTotal = receipt.totalAmount.round();
    _items = <TransactionItem>[
      for (final db.Transaction item in receipt.transactions)
        TransactionItem(
          name: item.itemName,
          qty: item.quantity,
          price: item.unitPrice.round(),
          category: widget.categoryName(item.categoryId),
        ),
    ];
  }

  int get _itemsTotal =>
      _items.fold(0, (int sum, TransactionItem i) => sum + i.subtotal);

  /// Difference between the printed total and the parsed items.
  ///
  /// Zero when everything lines up; non-zero when the receipt applied a
  /// discount/fee we did not model, or when the parser missed/misread a line.
  int get _totalAdjustment => _receiptTotal - _itemsTotal;

  Future<void> _editStore() async {
    final String? name = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: _StoreEditorSheet(initial: _store),
      ),
    );
    if (name == null || !mounted || name == _store) {
      return;
    }
    setState(() => _store = name);
  }

  Future<void> _editCategory(int index) async {
    final String current = _items[index].category;
    final String? selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) => _CategorySheet(current: current),
    );
    if (selected != null && selected != current) {
      final TransactionItem old = _items[index];
      setState(() {
        _items[index] = TransactionItem(
          name: old.name,
          qty: old.qty,
          price: old.price,
          category: selected,
        );
      });
    }
  }

  /// Opens the item editor and appends the result.
  ///
  /// The printed receipt total stays untouched on purpose: a hand-added item is
  /// not on the receipt, so it shows up as a difference in [._totalAdjustment]
  /// rather than silently rewriting what the paper says.
  Future<void> _addItem() async {
    final TransactionItem? item = await showModalBottomSheet<TransactionItem>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: _ItemEditorSheet(classifier: _maybeClassifier()),
      ),
    );
    if (item == null || !mounted) {
      return;
    }
    setState(() => _items.add(item));
  }

  /// Opens the item editor prefilled with [index] and applies the result.
  ///
  /// The printed total is never rewritten; see [._totalAdjustment].
  Future<void> _editItem(int index) async {
    final TransactionItem old = _items[index];
    final TransactionItem? updated =
        await showModalBottomSheet<TransactionItem>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: _ItemEditorSheet(initial: old, classifier: _maybeClassifier()),
      ),
    );
    if (updated == null || !mounted) {
      return;
    }
    setState(() => _items[index] = updated);
  }

  void _removeItem(int index) {
    setState(() => _items.removeAt(index));
  }

  @override
  Widget build(BuildContext context) {
    ThemeScope.watch(context);
    return Scaffold(
      key: ValueKey<AppPalette>(AppColors.palette),
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              title: 'Edit Transaksi',
              subtitle: 'Perbaiki data transaksi tersimpan',
              onBack: () => Navigator.maybePop(context),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 6, 22, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _StoreCard(store: _store, date: _date, onEdit: _editStore),
                    const SizedBox(height: 18),
                    _ReceiptPhotoSection(
                      imagePath: widget.receipt.imagePath,
                      expanded: _photoExpanded,
                      onToggle: () =>
                          setState(() => _photoExpanded = !_photoExpanded),
                    ),
                    const SizedBox(height: 18),
                    SectionHeader(
                      title: 'Daftar Item',
                      trailing: Text(
                        '${_items.length} item',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (int i = 0; i < _items.length; i++)
                      _ItemCard(
                        item: _items[i],
                        onEdit: () => _editItem(i),
                        onCategoryTap: () => _editCategory(i),
                        onDelete: () => _removeItem(i),
                      ),
                    if (_items.isEmpty) const _EmptyItemsNotice(),
                    const SizedBox(height: 4),
                    SecondaryButton(
                      label: 'Tambah Item',
                      icon: Icons.add,
                      onPressed: _addItem,
                    ),
                    const SizedBox(height: 18),
                    _TotalCard(
                      itemsTotal: _itemsTotal,
                      total: _receiptTotal,
                      adjustment: _totalAdjustment,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
              child: PrimaryButton(
                label: 'Simpan Perubahan',
                icon: Icons.check_circle_outline,
                onPressed: _save,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() => _saveEdits();

  /// Writes the edits back over the stored receipt and pops with `true`.
  ///
  /// Everything else on the stored receipt (photo, payment method, created
  /// date) is carried over untouched: this screen edits the transaction, not the
  /// evidence behind it. Popping with `true` is what tells the detail screen to
  /// reload its copy.
  Future<void> _saveEdits() async {
    final db.Receipt existing = widget.receipt;
    final ReceiptProvider provider =
        Provider.of<ReceiptProvider>(context, listen: false);

    final db.Receipt updated = db.Receipt(
      id: existing.id,
      storeName: _store,
      storeAddress: existing.storeAddress,
      transactionDate: _date,
      totalAmount: _receiptTotal.toDouble(),
      taxAmount: existing.taxAmount,
      subtotal: _itemsTotal.toDouble(),
      paymentMethod: existing.paymentMethod,
      receiptNumber: existing.receiptNumber,
      imagePath: existing.imagePath,
      ocrText: existing.ocrText,
      status: existing.status,
      notes: existing.notes,
      createdAt: existing.createdAt,
      transactions: <db.Transaction>[
        for (final TransactionItem i in _items)
          db.Transaction(
            receiptId: existing.id ?? 0,
            categoryId: _categoryIdFor(i.category),
            itemName: i.name,
            quantity: i.qty,
            unitPrice: i.price.toDouble(),
            totalPrice: i.subtotal.toDouble(),
            discount: 0,
            createdAt: DateTime.now(),
          ),
      ],
    );

    try {
      await provider.updateReceiptWithItems(updated);
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan perubahan: $error')),
      );
      return;
    }

    if (!mounted) {
      return;
    }
    Navigator.pop(context, true);
  }

  /// Maps a UI category name to its canonical SQLite category id.
  int _categoryIdFor(String category) => kCategoryIdForName(category);

  /// The app-wide classifier, or null when no provider is mounted.
  ///
  /// The item sheet works without a classifier (it simply never suggests), so a
  /// route or widget test that forgets the provider must not throw.
  ItemClassifier? _maybeClassifier() {
    try {
      return Provider.of<ItemClassifier>(context, listen: false);
    } catch (_) {
      return null;
    }
  }
}

/// Shown when the receipt has no line items; the user can add them manually.
class _EmptyItemsNotice extends StatelessWidget {
  const _EmptyItemsNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.edit_note_outlined, color: AppColors.amber),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Tidak ada item yang terbaca dari struk. '
              'Tambahkan item secara manual dengan tombol di bawah.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.textLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Receipt photo shown next to the corrections, collapsed by default.
///
/// A permanently full-height photo pushes the item list off screen. So the card
/// keeps a compact strip visible at all times (enough to confirm the right
/// photo was captured) and expands to a readable height on demand.
class _ReceiptPhotoSection extends StatelessWidget {
  const _ReceiptPhotoSection({
    required this.imagePath,
    required this.expanded,
    required this.onToggle,
  });

  final String? imagePath;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final bool available =
        imagePath != null &&
        imagePath!.isNotEmpty &&
        File(imagePath!).existsSync();
    if (!available) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SectionHeader(
          title: 'Foto Struk',
          trailing: TextButton(
            onPressed: onToggle,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  expanded ? 'Ringkas' : 'Tampilkan',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.orange,
                  ),
                ),
                Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                  color: AppColors.orange,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ReceiptPhotoPreview(
          imagePath: imagePath,
          heroTag: 'review-receipt-photo',
          height: expanded ? 420 : 96,
        ),
      ],
    );
  }
}

class _StoreCard extends StatelessWidget {
  const _StoreCard({
    required this.store,
    required this.date,
    required this.onEdit,
  });

  final String store;
  final DateTime date;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onEdit,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              const IconBox(icon: Icons.storefront_outlined),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      store,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      formatDateTime(date),
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.edit_outlined, size: 19, color: AppColors.amber),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.onEdit,
    required this.onCategoryTap,
    required this.onDelete,
  });

  final TransactionItem item;

  /// Tapping the card opens the item editor (name, qty, price, category).
  final VoidCallback onEdit;

  /// Tapping the category chip opens only the category picker.
  final VoidCallback onCategoryTap;

  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final Category c = categoryByName(item.category);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onEdit,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                IconBox(
                  icon: c.icon,
                  size: 40,
                  iconSize: 20,
                  background: c.color.withValues(alpha: 0.14),
                  color: c.color,
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textDark,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.edit_outlined,
                            size: 14,
                            color: AppColors.amber,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${item.qty} × ${rupiah(item.price)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: onCategoryTap,
                        borderRadius: BorderRadius.circular(8),
                        child: CategoryChip(
                          category: item.category,
                          dense: true,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      rupiah(item.subtotal),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: onDelete,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.delete_outline,
                          size: 16,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TotalCard extends StatelessWidget {
  const _TotalCard({
    required this.itemsTotal,
    required this.total,
    required this.adjustment,
  });

  /// Sum of the parsed line items.
  final int itemsTotal;

  /// Total printed on the receipt.
  final int total;

  /// `total - itemsTotal`; non-zero for receipt-level discounts or fees.
  final int adjustment;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: <Widget>[
          _row('Subtotal item', rupiah(itemsTotal)),
          const SizedBox(height: 10),
          _row(
            'Diskon & biaya lain',
            adjustment == 0
                ? 'Rp0'
                : '${adjustment < 0 ? '-' : '+'}'
                    '${rupiah(adjustment.abs())}',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: AppColors.border),
          ),
          Row(
            children: <Widget>[
              Text(
                'Total struk',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark,
                ),
              ),
              const Spacer(),
              Text(
                rupiah(total),
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Row(
      children: <Widget>[
        Text(
          label,
          style: TextStyle(fontSize: 13, color: AppColors.textLabel),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textDark,
          ),
        ),
      ],
    );
  }
}

class _CategorySheet extends StatelessWidget {
  const _CategorySheet({required this.current});

  final String current;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Pilih Kategori',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.textDark,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Flexible(
            // A transparent Material between the sheet's coloured background
            // and the ListTiles: without it Flutter warns that the tile ink
            // splashes are painted on the wrong surface (and the warning fails
            // widget tests).
            child: Material(
              type: MaterialType.transparency,
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  for (final Category c in kCategories)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: IconBox(
                        icon: c.icon,
                        size: 40,
                        iconSize: 20,
                        background: c.color.withValues(alpha: 0.14),
                        color: c.color,
                      ),
                      title: Text(
                        c.name,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textDark,
                        ),
                      ),
                      trailing: c.name == current
                          ? Icon(Icons.check_circle, color: AppColors.green)
                          : null,
                      onTap: () => Navigator.pop(context, c.name),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Sheet used to rename the store.
///
/// Returns the trimmed name, or null when the user backs out.
class _StoreEditorSheet extends StatefulWidget {
  const _StoreEditorSheet({required this.initial});

  final String initial;

  @override
  State<_StoreEditorSheet> createState() => _StoreEditorSheetState();
}

class _StoreEditorSheetState extends State<_StoreEditorSheet> {
  late final TextEditingController _name;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initial)
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.initial.length,
      );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Nama toko wajib diisi');
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Edit Nama Toko',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Perbaiki nama toko bila keliru.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
              const SizedBox(height: 18),
              _SheetField(
                controller: _name,
                hint: 'Contoh: Indomaret',
                error: _error,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'Simpan Nama Toko',
                icon: Icons.check_circle_outline,
                onPressed: _submit,
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Batal',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sheet used to add or edit a line item.
///
/// Returns the resulting [TransactionItem], or null when the user backs out.
/// Passing [initial] switches the sheet into edit mode: the fields are
/// prefilled and the button reads "Simpan Perubahan".
///
/// When [classifier] is provided, typing an item name fills the category chip
/// automatically. A manual category choice always wins, and edit mode never
/// re-categorises an existing item on its own.
class _ItemEditorSheet extends StatefulWidget {
  const _ItemEditorSheet({this.initial, this.classifier});

  final TransactionItem? initial;

  /// Optional on purpose: a missing provider must not break the sheet.
  final ItemClassifier? classifier;

  @override
  State<_ItemEditorSheet> createState() => _ItemEditorSheetState();
}

class _ItemEditorSheetState extends State<_ItemEditorSheet> {
  /// Jeda sebelum klasifikasi dijalankan, agar tidak berjalan di setiap ketukan.
  static const Duration _suggestDelay = Duration(milliseconds: 250);

  late final TextEditingController _name;
  late final TextEditingController _price;
  late int _qty;
  late String _category;
  String? _nameError;
  String? _priceError;

  /// Timer debounce klasifikasi; dibatalkan saat sheet ditutup.
  Timer? _suggestDebounce;

  /// True setelah pengguna memilih kategori sendiri. Saran otomatis berhenti
  /// agar pilihan manual tidak pernah ditimpa.
  bool _categoryTouched = false;

  /// True bila saran terakhir masih di bawah ambang review.
  bool _checkHint = false;

  bool get _isEditing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final TransactionItem? initial = widget.initial;
    _name = TextEditingController(text: initial?.name ?? '');
    _price = TextEditingController(
      text: initial == null ? '' : '${initial.price}',
    );
    _qty = initial?.qty ?? 1;
    _category = initial?.category ?? 'Lainnya';
  }

  @override
  void dispose() {
    _suggestDebounce?.cancel();
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  int get _priceValue => int.tryParse(_price.text) ?? 0;

  int get _subtotal => _qty * _priceValue;

  /// Menjadwalkan saran kategori setelah pengguna berhenti mengetik.
  ///
  /// Saran sengaja dilewati saat mode edit: membuka item lama tidak boleh
  /// diam-diam mengubah kategorinya hanya karena namanya diketik ulang.
  ///
  /// Saat pengguna sudah memilih kategori sendiri, klasifikasi tetap dijalankan
  /// tetapi hanya untuk petunjuk "perlu dicek": chip tidak boleh disentuh.
  void _onNameChanged(String _) {
    _suggestDebounce?.cancel();
    if (_isEditing || widget.classifier == null) {
      return;
    }
    _suggestDebounce = Timer(_suggestDelay, _applySuggestion);
  }

  /// Menerapkan hasil klasifikasi untuk isi field nama saat ini.
  ///
  /// Chip hanya diisi bila pengguna belum memilih sendiri. Tebakan yang masih
  /// di bawah ambang review tetap dipakai (chip `Lainnya` atau tebakan lama
  /// bukan pilihan pengguna) sambil menampilkan "Kategori perlu dicek", supaya
  /// chip tidak pernah bertentangan dengan nama yang sedang diketik.
  void _applySuggestion() {
    if (!mounted) {
      return;
    }
    final ItemClassifier? classifier = widget.classifier;
    if (classifier == null) {
      return;
    }

    final SuggestedCategory? suggestion =
        suggestCategory(classifier, _name.text);
    setState(() {
      if (suggestion == null) {
        _checkHint = false;
        if (!_categoryTouched) {
          // Nama dikosongkan atau tidak menghasilkan prediksi: tebakan lama
          // tidak boleh bertahan.
          _category = kCategoryNameForId(kFallbackCategoryId);
        }
        return;
      }
      _checkHint = suggestion.showCheckHint;
      if (!_categoryTouched) {
        // `label` adalah label model; state `_category` memakai nama kategori
        // aplikasi, jadi id-nya yang dipetakan.
        _category = kCategoryNameForId(suggestion.categoryId);
      }
    });
  }

  Future<void> _pickCategory() async {
    // Ketukan pada chip membatalkan saran yang mungkin masih tertunda, supaya
    // pilihan pengguna tidak bertabrakan dengan timer.
    _suggestDebounce?.cancel();
    final String? selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) => _CategorySheet(current: _category),
    );
    if (selected == null || !mounted) {
      return;
    }
    setState(() {
      _category = selected;
      _categoryTouched = true;
      _checkHint = false;
    });
  }

  void _submit() {
    final String name = _name.text.trim();
    final int price = _priceValue;
    setState(() {
      _nameError = name.isEmpty ? 'Nama item wajib diisi' : null;
      _priceError = price <= 0 ? 'Harga harus lebih dari 0' : null;
    });
    if (_nameError != null || _priceError != null) {
      return;
    }
    Navigator.pop(
      context,
      TransactionItem(
        name: name,
        qty: _qty,
        price: price,
        category: _category,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _isEditing ? 'Edit Item' : 'Tambah Item',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _isEditing
                    ? 'Perbaiki nama, jumlah, atau harga item.'
                    : 'Lengkapi nama, jumlah, dan harga item.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
              const SizedBox(height: 18),
              _SheetField(
                label: 'Nama item',
                controller: _name,
                hint: 'Contoh: Indomie Goreng',
                error: _nameError,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                onChanged: _onNameChanged,
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SheetLabel('Jumlah'),
                        const SizedBox(height: 8),
                        _QtyStepper(
                          value: _qty,
                          onChanged: (int v) => setState(() => _qty = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: _SheetField(
                      label: 'Harga satuan',
                      controller: _price,
                      hint: '0',
                      prefixText: 'Rp ',
                      error: _priceError,
                      keyboardType: TextInputType.number,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      onChanged: (String _) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SheetLabel('Kategori'),
              const SizedBox(height: 8),
              Material(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  onTap: _pickCategory,
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: <Widget>[
                        CategoryChip(category: _category),
                        const Spacer(),
                        Text(
                          'Ubah',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.orange,
                          ),
                        ),
                        Icon(Icons.expand_more, size: 16, color: AppColors.orange),
                      ],
                    ),
                  ),
                ),
              ),
              if (_checkHint) ...<Widget>[
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.info_outline,
                      size: 13,
                      color: AppColors.amber,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Kategori perlu dicek',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.amber,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.iconBox,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: <Widget>[
                    Text(
                      'Subtotal',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textLabel,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      rupiah(_subtotal),
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: _isEditing ? 'Simpan Perubahan' : 'Tambah Item',
                icon: Icons.check_circle_outline,
                onPressed: _submit,
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Batal',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetField extends StatelessWidget {
  const _SheetField({
    required this.controller,
    required this.hint,
    this.label,
    this.error,
    this.keyboardType,
    this.inputFormatters,
    this.autofocus = false,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    this.onSubmitted,
    this.prefixText,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final String? label;
  final String? error;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final bool autofocus;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final String? prefixText;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (label != null) ...<Widget>[
          SheetLabel(label!),
          const SizedBox(height: 8),
        ],
        Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: error == null ? AppColors.border : AppColors.red,
              width: 1.2,
            ),
          ),
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            autofocus: autofocus,
            textCapitalization: textCapitalization,
            textInputAction: textInputAction,
            onSubmitted: onSubmitted,
            onChanged: onChanged,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textDark,
            ),
            decoration: InputDecoration(
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              hintText: hint,
              hintStyle: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w400,
                color: AppColors.textMuted,
              ),
              prefixText: prefixText,
              prefixStyle: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textLabel,
              ),
              border: InputBorder.none,
            ),
          ),
        ),
        if (error != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            error!,
            style: TextStyle(fontSize: 11.5, color: AppColors.red),
          ),
        ],
      ],
    );
  }
}

class _QtyStepper extends StatelessWidget {
  const _QtyStepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: 1.2),
      ),
      child: Row(
        children: <Widget>[
          _stepButton(
            icon: Icons.remove,
            onTap: value > 1 ? () => onChanged(value - 1) : null,
          ),
          Expanded(
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textDark,
              ),
            ),
          ),
          _stepButton(
            icon: Icons.add,
            onTap: value < 999 ? () => onChanged(value + 1) : null,
          ),
        ],
      ),
    );
  }

  Widget _stepButton({required IconData icon, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 44,
        height: 48,
        child: Icon(
          icon,
          size: 18,
          color: onTap == null ? AppColors.textMuted : AppColors.textDark,
        ),
      ),
    );
  }
}

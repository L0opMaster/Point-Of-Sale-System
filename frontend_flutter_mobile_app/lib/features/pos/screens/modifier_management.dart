import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/modifier_models.dart';
import '../providers/modifier_provider.dart';
import '../providers/product_provider.dart';
import 'create_modifier.dart';
import 'modifier_product_assignment_screen.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/widgets/pos_filter_dropdown.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/utils/bilingual.dart';
import '../../../core/utils/l10n_extensions.dart';

class ModifierManagement extends ConsumerStatefulWidget {
  const ModifierManagement({super.key});

  @override
  ConsumerState<ModifierManagement> createState() {
    return _ModifierManagementState();
  }
}

class _ModifierManagementState extends ConsumerState<ModifierManagement> {
  // Show 10 modifier groups on each page.
  static const int _pageSize = 6;

  int _currentPage = 0;

  // Selected modifier IDs remain selected when changing pages.
  final Set<int> _selectedModifierIds = {};

  final TextEditingController _searchCtl = TextEditingController();

  /// Filters on a group's own settings, applied on top of search: null shows
  /// every group, true / false keep only the groups where that setting is on
  /// / off.
  bool? _requiredFilter;
  bool? _multiSelectFilter;

  @override
  void initState() {
    super.initState();

    Future.microtask(() {
      ref.read(modifiersProvider.notifier).loadGroups();
    });
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  void _search(String query) {
    setState(() {
      _currentPage = 0;
    });
  }

  void _setRequiredFilter(bool? value) {
    setState(() {
      _requiredFilter = value;
      _currentPage = 0;
    });
  }

  void _setMultiSelectFilter(bool? value) {
    setState(() {
      _multiSelectFilter = value;
      _currentPage = 0;
    });
  }

  /// Toolbar dropdown: only groups a customer must (or need not) pick from.
  Widget _buildRequiredFilter() {
    final l10n = context.l10n;
    return PosFilterDropdown<bool>(
      value: _requiredFilter,
      allLabel: l10n.modifierManagementFilterRequiredAll,
      options: [
        PosFilterOption(value: true, label: l10n.commonRequired),
        PosFilterOption(value: false, label: l10n.commonOptional),
      ],
      onChanged: _setRequiredFilter,
    );
  }

  /// Toolbar dropdown: only groups that allow picking several options (or
  /// just one).
  Widget _buildMultiSelectFilter() {
    final l10n = context.l10n;
    return PosFilterDropdown<bool>(
      value: _multiSelectFilter,
      allLabel: l10n.modifierManagementFilterMultiAll,
      options: [
        PosFilterOption(value: true, label: l10n.modifierManagementFilterMulti),
        PosFilterOption(
          value: false,
          label: l10n.modifierManagementFilterSingle,
        ),
      ],
      onChanged: _setMultiSelectFilter,
    );
  }

  Future<void> _openCreateModifier() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) {
          return const CreateModifier();
        },
      ),
    );

    if (!mounted) return;

    if (result == true) {
      await ref.read(modifiersProvider.notifier).loadGroups();

      if (!mounted) return;

      // Return to first page after adding a modifier.
      setState(() {
        _currentPage = 0;
      });
    }
  }

  Future<void> _openEditModifier(ModifierGroupResponse modifier) async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) {
          return CreateModifier(initialModifier: modifier);
        },
      ),
    );

    if (!mounted) return;

    if (result == true) {
      await ref.read(modifiersProvider.notifier).loadGroups();
    }
  }

  void _toggleModifier(int modifierId, bool selected) {
    setState(() {
      if (selected) {
        _selectedModifierIds.add(modifierId);
      } else {
        _selectedModifierIds.remove(modifierId);
      }
    });
  }

  /// Selects or deselects only the modifiers visible
  /// on the current page.
  Future<void> _deleteSelectedModifiers() async {
    if (_selectedModifierIds.isEmpty) return;

    final numberSelected = _selectedModifierIds.length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(dialogContext.l10n.modifierManagementDeleteDialogTitle),
          content: Text(
            dialogContext.l10n.modifierManagementDeleteDialogMessage(
              numberSelected.toString(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: Text(dialogContext.l10n.commonCancel.toUpperCase()),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              child: Text(
                dialogContext.l10n.commonDelete.toUpperCase(),
                style: const TextStyle(color: Colors.red),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    final idsToDelete = _selectedModifierIds.toList();

    try {
      for (final modifierId in idsToDelete) {
        await ref.read(modifiersProvider.notifier).deleteModifier(modifierId);
      }

      if (!mounted) return;

      final remainingGroups = ref.read(modifiersProvider).groups;

      final totalPages = remainingGroups.isEmpty
          ? 1
          : (remainingGroups.length / _pageSize).ceil();

      setState(() {
        _selectedModifierIds.clear();

        // Move backward when the last page becomes empty.
        if (_currentPage >= totalPages) {
          _currentPage = totalPages - 1;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.modifierManagementDeleteSuccess(
              idsToDelete.length.toString(),
            ),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;

      final error =
          ref.read(modifiersProvider).error ??
          context.l10n.modifierManagementDeleteFailedDefault;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _refreshModifiers() async {
    await ref.read(modifiersProvider.notifier).loadGroups();

    if (!mounted) return;

    final groups = ref.read(modifiersProvider).groups;
    final totalPages = groups.isEmpty ? 1 : (groups.length / _pageSize).ceil();

    setState(() {
      _selectedModifierIds.removeWhere(
        (id) => !groups.any((group) => group.id == id),
      );

      if (_currentPage >= totalPages) {
        _currentPage = totalPages - 1;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final modifierState = ref.watch(modifiersProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF7F7F7),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateModifier,
        icon: const Icon(Icons.add),
        label: Text(context.l10n.customerManagementAddButton),
      ),
      appBar: AppBar(
        automaticallyImplyLeading: true,
        title: Text(context.l10n.modifierManagementTitle),
        // backgroundColor: Colors.white,
        // foregroundColor: Colors.black87,
        elevation: 1,
      ),
      body: SafeArea(
        child: Builder(
          builder: (context) {
            if (modifierState.isLoading && modifierState.groups.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }

            if (modifierState.error != null && modifierState.groups.isEmpty) {
              return _buildErrorState(modifierState.error!);
            }

            if (modifierState.groups.isEmpty) {
              return _buildEmptyState();
            }

            final query = _searchCtl.text.trim().toLowerCase();

            final filteredGroups = query.isEmpty
                ? modifierState.groups
                : modifierState.groups.where((group) {
                    final nameMatches = group.nameEn.toLowerCase().contains(
                      query,
                    );

                    final optionMatches = group.options.any(
                      (option) => option.nameEn.toLowerCase().contains(query),
                    );

                    return nameMatches || optionMatches;
                  }).toList();

            // The Required / multiple-selection filters narrow the search result.
            final visibleGroups = filteredGroups.where((group) {
              final requiredFilter = _requiredFilter;
              final multiSelectFilter = _multiSelectFilter;
              return (requiredFilter == null ||
                      group.isRequired == requiredFilter) &&
                  (multiSelectFilter == null ||
                      group.multiSelect == multiSelectFilter);
            }).toList();

            return _buildModifierList(visibleGroups);
          },
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 650),
          child: Card(
            color: Colors.white,
            elevation: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 45),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 105,
                    height: 105,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.tune_rounded,
                      size: 52,
                      color: Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    context.l10n.modifierManagementEmptyTitle,
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    context.l10n.modifierManagementEmptyDescription,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 18, color: Colors.black54),
                  ),
                  const SizedBox(height: 28),
                  ElevatedButton.icon(
                    onPressed: _openCreateModifier,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PosTheme.primaryGreen,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(165, 54),
                    ),
                    icon: const Icon(Icons.add),
                    label: Text(
                      context.l10n.modifierManagementAddModifier,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Phone list: search and the two filters on top, one card per modifier
  /// group (tap edits, long-press selects for deleting, the box icon assigns
  /// products), and an Add button. The desktop table is not used here.
  Widget _buildModifierList(List<ModifierGroupResponse> groups) {
    final selecting = _selectedModifierIds.isNotEmpty;
    return RefreshIndicator(
      onRefresh: _refreshModifiers,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              controller: _searchCtl,
              onChanged: _search,
              decoration: InputDecoration(
                hintText: context.l10n.commonSearch,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _buildRequiredFilter(),
                const SizedBox(width: 8),
                _buildMultiSelectFilter(),
              ],
            ),
          ),
          if (selecting)
            ListTile(
              dense: true,
              title: Text(
                '${_selectedModifierIds.length} ${context.l10n.customerManagementSelectedSuffix}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: _deleteSelectedModifiers,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () =>
                        setState(() => _selectedModifierIds.clear()),
                  ),
                ],
              ),
            ),
          Expanded(
            child: groups.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 100),
                      Center(
                        child: Text(
                          context.l10n.customerManagementNoResultsTitle,
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
                    itemCount: groups.length,
                    itemBuilder: (_, i) => _buildModifierRow(groups[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildModifierRow(ModifierGroupResponse group) {
    final selected = _selectedModifierIds.contains(group.id);
    final lang = ref.watch(appLanguageProvider);
    final optionNames = group.options.isEmpty
        ? context.l10n.modifierManagementNoOptions
        : group.options.map((o) => o.localizedName(lang)).join(', ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: selected ? PosTheme.primaryGreen.withValues(alpha: 0.08) : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(PosTheme.radiusMedium),
        onTap: () => _selectedModifierIds.isNotEmpty
            ? _toggleModifier(group.id, !selected)
            : _openEditModifier(group),
        onLongPress: () => _toggleModifier(group.id, !selected),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: PosTheme.primaryGreen,
                child: Icon(
                  selected ? Icons.check : Icons.description_outlined,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.localizedName(lang),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      optionNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.l10n.modifierManagementApplyToProductsTooltip,
                onPressed: () => _openAssignProducts(group),
                icon: const Icon(Icons.inventory_2_outlined),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openAssignProducts(ModifierGroupResponse group) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ModifierProductAssignmentScreen(group: group),
      ),
    );

    if (saved == true && mounted) {
      await ref.read(modifiersProvider.notifier).loadGroups();
      await ref.read(productsProvider.notifier).refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.modifierManagementProductsUpdated(
              group.localizedName(ref.read(appLanguageProvider)),
            ),
          ),
        ),
      );
    }
  }

  Widget _buildErrorState(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Colors.red),
            const SizedBox(height: 16),
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _refreshModifiers,
              child: Text(context.l10n.commonRetry.toUpperCase()),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class CategoryChips extends StatefulWidget {
  final void Function(String) onSelect;
  final String? selectedCategory;

  const CategoryChips({
    required this.onSelect,
    this.selectedCategory,
    super.key,
  });

  @override
  State<CategoryChips> createState() => _CategoryChipsState();
}

class _CategoryChipsState extends State<CategoryChips> {
  List<String> categories = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await rootBundle.loadString('assets/categories.json');
      final List<dynamic> arr = json.decode(s) as List<dynamic>;
      if (!mounted) return;
      setState(() => categories = arr.cast<String>());
    } catch (_) {
      if (!mounted) return;
      setState(() => categories = ['trending', 'hindi', 'romantic', 'workout']);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selectedCategory?.trim().toLowerCase();

    return SizedBox(
      height: 52,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (ctx, i) {
          final c = categories[i];
          final isSelected = selected == c.toLowerCase();
          final label = c.isNotEmpty
              ? c[0].toUpperCase() + c.substring(1)
              : c;

          return ChoiceChip(
            label: Text(label),
            selected: isSelected,
            onSelected: (_) => widget.onSelect(c),
            selectedColor: Colors.deepPurpleAccent.withValues(alpha: 0.55),
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            side: BorderSide(
              color: isSelected
                  ? Colors.purpleAccent.withValues(alpha: 0.8)
                  : Colors.white.withValues(alpha: 0.12),
            ),
            labelStyle: TextStyle(
              color: isSelected ? Colors.white : Colors.white70,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
            ),
          );
        },
      ),
    );
  }
}

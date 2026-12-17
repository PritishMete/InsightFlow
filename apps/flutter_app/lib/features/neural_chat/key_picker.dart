import 'package:flutter/material.dart';

class KeyPicker extends StatelessWidget {
  const KeyPicker({
    super.key,
    required this.choices,
    required this.selectedKey,
    required this.onSelect,
    this.busy = false,
    this.onCreate,
  });
  final bool busy;
  final VoidCallback? onCreate;
  final List choices;
  final String? selectedKey;
  final ValueChanged<String> onSelect;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: Column(
      children: [
        DropdownButton<String>(
          isExpanded: true,
          hint: const Text('Choose a key or review conflicts'),
          value: selectedKey,
          items: [
            for (final option in choices)
              DropdownMenuItem<String>(
                value: option['label'] as String,
                child: Text(
                  (option['review'] == true ? 'Review ' : '') +
                      option['label'].toString(),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: busy
              ? null
              : (value) {
                  if (value != null) onSelect(value);
                },
        ),
        if (onCreate != null &&
            selectedKey != null &&
            choices.any(
              (o) =>
                  o['label'] == selectedKey &&
                  o['recommended'] == true &&
                  o['kind'] != 'derived_url_identifier',
            ))
          FilledButton.icon(
            onPressed: busy ? null : onCreate,
            icon: const Icon(Icons.post_add),
            label: Text(busy ? 'Creating sheet...' : 'Create new sheet'),
          ),
      ],
    ),
  );
}

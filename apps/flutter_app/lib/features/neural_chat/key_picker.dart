import 'package:flutter/material.dart';

class KeyPicker extends StatelessWidget {
  const KeyPicker({
    super.key,
    required this.choices,
    required this.selectedKey,
    required this.onSelect,
  });
  final List choices;
  final String? selectedKey;
  final ValueChanged<String> onSelect;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: DropdownButton<String>(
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
      onChanged: (value) {
        if (value != null) onSelect(value);
      },
    ),
  );
}

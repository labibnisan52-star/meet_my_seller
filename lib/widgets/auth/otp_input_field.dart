import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:meet_my_app_seller/theme/app_theme.dart';

class OtpInputField extends StatefulWidget {
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onCompleted;
  final bool enabled;

  const OtpInputField({
    super.key,
    required this.onChanged,
    this.onCompleted,
    this.enabled = true,
  });

  @override
  State<OtpInputField> createState() => OtpInputFieldState();
}

class OtpInputFieldState extends State<OtpInputField> {
  static const int _length = 6;

  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;
  late final List<FocusNode> _keyFocusNodes;
  bool _isUpdatingProgrammatically = false;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(_length, (_) => TextEditingController());
    _focusNodes = List.generate(_length, (_) => FocusNode());
    _keyFocusNodes = List.generate(_length, (_) => FocusNode());

    for (final node in _focusNodes) {
      node.addListener(_onFocusChange);
    }
  }

  void _onFocusChange() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    for (final node in _focusNodes) {
      node.removeListener(_onFocusChange);
      node.dispose();
    }
    for (final node in _keyFocusNodes) {
      node.dispose();
    }
    for (final ctrl in _controllers) {
      ctrl.dispose();
    }
    super.dispose();
  }

  String get currentCode =>
      _controllers.map((c) => c.text.trim()).join();

  void clear() {
    _isUpdatingProgrammatically = true;
    for (final ctrl in _controllers) {
      ctrl.clear();
    }
    _isUpdatingProgrammatically = false;
    setState(() {});
    widget.onChanged('');
    if (_focusNodes.isNotEmpty) {
      _focusNodes.first.requestFocus();
    }
  }

  void _handleTextChanged(int index, String rawValue) {
    if (_isUpdatingProgrammatically) return;

    final digits = rawValue.replaceAll(RegExp(r'\D'), '');

    // Handle multi-digit paste or SMS autofill
    if (digits.length > 1) {
      _applyBulkDigits(index, digits);
      return;
    }

    if (digits.length == 1) {
      // Keep only the single digit in this controller
      if (_controllers[index].text != digits) {
        _isUpdatingProgrammatically = true;
        _controllers[index].value = TextEditingValue(
          text: digits,
          selection: const TextSelection.collapsed(offset: 1),
        );
        _isUpdatingProgrammatically = false;
      }

      if (index < _length - 1) {
        _focusNodes[index + 1].requestFocus();
      } else {
        _focusNodes[index].unfocus();
      }
    }

    setState(() {});
    _notifyCodeChange();
  }

  void _applyBulkDigits(int startIndex, String digits) {
    _isUpdatingProgrammatically = true;

    // If 6 digits are pasted anywhere, fill from box 0
    final int targetStart = digits.length >= _length ? 0 : startIndex;
    int lastFilled = targetStart;

    for (int i = 0; i < digits.length && (targetStart + i) < _length; i++) {
      final boxIndex = targetStart + i;
      _controllers[boxIndex].value = TextEditingValue(
        text: digits[i],
        selection: const TextSelection.collapsed(offset: 1),
      );
      lastFilled = boxIndex;
    }

    _isUpdatingProgrammatically = false;

    if (lastFilled < _length - 1) {
      _focusNodes[lastFilled + 1].requestFocus();
    } else {
      _focusNodes[_length - 1].unfocus();
    }

    setState(() {});
    _notifyCodeChange();
  }

  void _handleKeyEvent(int index, KeyEvent event) {
    if (event is! KeyDownEvent) return;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      if (_controllers[index].text.isEmpty && index > 0) {
        _isUpdatingProgrammatically = true;
        _controllers[index - 1].clear();
        _isUpdatingProgrammatically = false;
        _focusNodes[index - 1].requestFocus();
        setState(() {});
        _notifyCodeChange();
      }
    }
  }

  void _notifyCodeChange() {
    final code = currentCode;
    widget.onChanged(code);
    if (code.length == _length &&
        _controllers.every((c) => c.text.trim().length == 1)) {
      widget.onCompleted?.call(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(_length, (index) {
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                left: index == 0 ? 0 : 4,
                right: index == _length - 1 ? 0 : 4,
              ),
              child: _OtpDigitBox(
                controller: _controllers[index],
                focusNode: _focusNodes[index],
                keyFocusNode: _keyFocusNodes[index],
                enabled: widget.enabled,
                isFirst: index == 0,
                onChanged: (v) => _handleTextChanged(index, v),
                onKeyEvent: (e) => _handleKeyEvent(index, e),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _OtpDigitBox extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final FocusNode keyFocusNode;
  final bool enabled;
  final bool isFirst;
  final ValueChanged<String> onChanged;
  final ValueChanged<KeyEvent> onKeyEvent;

  const _OtpDigitBox({
    required this.controller,
    required this.focusNode,
    required this.keyFocusNode,
    required this.enabled,
    required this.isFirst,
    required this.onChanged,
    required this.onKeyEvent,
  });

  @override
  Widget build(BuildContext context) {
    final bool hasFocus = focusNode.hasFocus;
    final bool hasValue = controller.text.isNotEmpty;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      height: 54,
      decoration: BoxDecoration(
        color: hasFocus ? AppTheme.authOtpActiveBg : AppTheme.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hasFocus
              ? AppTheme.authOtpActiveBorder
              : AppTheme.authInputBorder,
          width: hasFocus ? 1.5 : 1.0,
        ),
      ),
      alignment: Alignment.center,
      child: KeyboardListener(
        focusNode: keyFocusNode,
        onKeyEvent: onKeyEvent,
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          autofocus: isFirst,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          textAlign: TextAlign.center,
          maxLines: 1,
          autofillHints: const [AutofillHints.oneTimeCode],
          cursorColor: AppTheme.authOtpActiveBorder,
          cursorWidth: 1.8,
          cursorHeight: 22,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          style: GoogleFonts.inter(
            color: AppTheme.authNavy,
            fontSize: 20,
            fontWeight: FontWeight.w600,
            height: 1.1,
          ),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.zero,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            counterText: '',
            hintText: (!hasFocus && !hasValue) ? '·' : null,
            hintStyle: GoogleFonts.inter(
              color: AppTheme.authTextMuted,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              height: 1.0,
            ),
          ),
          onTap: () {
            controller.selection = TextSelection.fromPosition(
              TextPosition(offset: controller.text.length),
            );
          },
          onChanged: onChanged,
        ),
      ),
    );
  }
}


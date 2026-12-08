import 'package:flutter/material.dart';
import '../api/api_client.dart';
import '../i18n/app_localization.dart';

class ChangePasswordDialog extends StatefulWidget {
  const ChangePasswordDialog({
    super.key,
    required this.api,
    required this.employeeNo,
  });
  final ApiClient api;
  final String employeeNo;

  @override
  State<ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<ChangePasswordDialog> {
  final _form = GlobalKey<FormState>();
  late final _employee = TextEditingController(text: widget.employeeNo);
  final _oldPassword = TextEditingController();
  final _newPassword = TextEditingController();
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.changeEmployeePassword(
        employeeNo: _employee.text.trim(),
        oldPassword: _oldPassword.text,
        newPassword: _newPassword.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _employee.dispose();
    _oldPassword.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(context.tr('修改密码')),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _employee,
                enabled: !_saving,
                decoration: InputDecoration(labelText: context.tr('工号')),
                validator: (v) =>
                    v!.trim().isEmpty ? context.tr('请输入工号') : null,
              ),
              TextFormField(
                controller: _oldPassword,
                enabled: !_saving,
                obscureText: true,
                decoration: InputDecoration(labelText: context.tr('旧密码')),
                validator: (v) => v!.isEmpty ? context.tr('请输入旧密码') : null,
              ),
              TextFormField(
                controller: _newPassword,
                enabled: !_saving,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: context.tr('新密码（4–8位数字或字母）'),
                ),
                validator: (v) =>
                    RegExp(r'^[A-Za-z0-9]{4,8}$').hasMatch(v ?? '')
                    ? null
                    : context.tr('密码必须为4–8位数字或字母'),
              ),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(context.tr('取消')),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(context.tr('保存')),
        ),
      ],
    ),
  );
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MonopolyNfcQrApp());
}

enum AppMode { banker, player }

enum TxType { credit, debit, transfer }

class PlayerCard {
  final String id;
  String name;
  int balance;
  int colorValue;
  String? nfcUid;

  PlayerCard({
    required this.id,
    required this.name,
    required this.balance,
    required this.colorValue,
    this.nfcUid,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'balance': balance,
        'colorValue': colorValue,
        'nfcUid': nfcUid,
      };

  factory PlayerCard.fromJson(Map<String, dynamic> j) => PlayerCard(
        id: j['id'] as String,
        name: j['name'] as String,
        balance: (j['balance'] as num).toInt(),
        colorValue: (j['colorValue'] as num).toInt(),
        nfcUid: j['nfcUid'] as String?,
      );
}

class BankTransaction {
  final String id;
  final TxType type;
  final String? fromId;
  final String? toId;
  final String fromName;
  final String toName;
  final int amount;
  final String note;
  final int ts;

  BankTransaction({
    required this.id,
    required this.type,
    this.fromId,
    this.toId,
    required this.fromName,
    required this.toName,
    required this.amount,
    required this.note,
    required this.ts,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'fromId': fromId,
        'toId': toId,
        'fromName': fromName,
        'toName': toName,
        'amount': amount,
        'note': note,
        'ts': ts,
      };

  factory BankTransaction.fromJson(Map<String, dynamic> j) => BankTransaction(
        id: j['id'] as String,
        type: TxType.values.firstWhere((e) => e.name == j['type']),
        fromId: j['fromId'] as String?,
        toId: j['toId'] as String?,
        fromName: j['fromName'] as String? ?? '',
        toName: j['toName'] as String? ?? '',
        amount: (j['amount'] as num).toInt(),
        note: j['note'] as String? ?? '',
        ts: (j['ts'] as num).toInt(),
      );
}

class MonopolyNfcQrApp extends StatelessWidget {
  const MonopolyNfcQrApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Монополия Банк NFC + QR',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF10B981),
        scaffoldBackgroundColor: const Color(0xFF090D16),
        cardTheme: CardTheme(
          color: const Color(0xFF111827),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
      ),
      home: const BankHomeScreen(),
    );
  }
}

class BankHomeScreen extends StatefulWidget {
  const BankHomeScreen({super.key});

  @override
  State<BankHomeScreen> createState() => _BankHomeScreenState();
}

class _BankHomeScreenState extends State<BankHomeScreen> {
  static const _storageKey = 'monopoly_nfc_qr_bank_v2';
  static const _palette = [
    0xFF059669,
    0xFFE11D48,
    0xFF0284C7,
    0xFFD97706,
    0xFF7C3AED,
    0xFF475569,
  ];

  AppMode _mode = AppMode.banker;
  TxType _txType = TxType.credit;
  String _currency = '₽';
  int _startBalance = 1500;
  int _goBonus = 200;

  List<PlayerCard> _players = [];
  List<BankTransaction> _txs = [];
  List<String> _appliedTxIds = [];

  String? _primaryPlayerId;
  String? _secondaryPlayerId;
  String? _activePlayerCardId;

  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _numFmt = NumberFormat.decimalPattern('ru');

  bool _nfcAvailable = false;
  bool _nfcBusy = false;

  @override
  void initState() {
    super.initState();
    _initData();
    _checkNfc();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkNfc() async {
    try {
      final avail = await NfcManager.instance.isAvailable();
      if (mounted) setState(() => _nfcAvailable = avail);
    } catch (_) {
      if (mounted) setState(() => _nfcAvailable = false);
    }
  }

  Future<void> _initData() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null) {
      try {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        final players = (data['players'] as List)
            .map((e) => PlayerCard.fromJson(e as Map<String, dynamic>))
            .toList();
        final txs = (data['txs'] as List? ?? [])
            .map((e) => BankTransaction.fromJson(e as Map<String, dynamic>))
            .toList();
        final applied = (data['appliedTxIds'] as List? ?? []).map((e) => e.toString()).toList();
        if (players.isNotEmpty) {
          setState(() {
            _currency = data['currency'] as String? ?? '₽';
            _startBalance = (data['startBalance'] as num?)?.toInt() ?? 1500;
            _goBonus = (data['goBonus'] as num?)?.toInt() ?? 200;
            _players = players;
            _txs = txs;
            _appliedTxIds = applied;
            _primaryPlayerId = players.first.id;
            _secondaryPlayerId = players.length > 1 ? players[1].id : players.first.id;
            _activePlayerCardId = players.first.id;
          });
          return;
        }
      } catch (_) {}
    }

    setState(() {
      _players = [
        PlayerCard(id: 'MP-1001', name: 'Алексей', balance: _startBalance, colorValue: _palette[0]),
        PlayerCard(id: 'MP-1002', name: 'Мария', balance: _startBalance, colorValue: _palette[1]),
        PlayerCard(id: 'MP-1003', name: 'Дмитрий', balance: _startBalance, colorValue: _palette[2]),
        PlayerCard(id: 'MP-1004', name: 'Ольга', balance: _startBalance, colorValue: _palette[3]),
      ];
      _primaryPlayerId = _players.first.id;
      _secondaryPlayerId = _players[1].id;
      _activePlayerCardId = _players.first.id;
    });
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode({
      'currency': _currency,
      'startBalance': _startBalance,
      'goBonus': _goBonus,
      'players': _players.map((p) => p.toJson()).toList(),
      'txs': _txs.map((t) => t.toJson()).toList(),
      'appliedTxIds': _appliedTxIds,
    });
    await prefs.setString(_storageKey, payload);
  }

  PlayerCard? _findPlayer(String? id) {
    if (id == null) return null;
    for (final p in _players) {
      if (p.id == id) return p;
    }
    return null;
  }

  String _encodeCardPayload(PlayerCard p) {
    return 'MPCARD:${p.id}:${Uri.encodeComponent(p.name)}:${p.colorValue}:${p.balance}';
  }

  String _encodeTxPayload(BankTransaction tx) {
    final compact = {
      'i': tx.id,
      'o': tx.type.name,
      'f': tx.fromId,
      't': tx.toId,
      'fn': tx.fromName,
      'tn': tx.toName,
      'a': tx.amount,
      'n': tx.note,
      'ts': tx.ts,
    };
    final b64 = base64UrlEncode(utf8.encode(jsonEncode(compact))).replaceAll('=', '');
    return 'MPTX:$b64';
  }

  BankTransaction? _decodeTxPayload(String raw) {
    try {
      final clean = raw.trim().replaceFirst(RegExp(r'^MPTX:'), '');
      final padLen = (4 - clean.length % 4) % 4;
      final padded = clean + ('=' * padLen);
      final map = jsonDecode(utf8.decode(base64Url.decode(padded))) as Map<String, dynamic>;
      final opName = map['o'] as String;
      final type = TxType.values.firstWhere((e) => e.name == opName);
      return BankTransaction(
        id: map['i'] as String,
        type: type,
        fromId: map['f'] as String?,
        toId: map['t'] as String?,
        fromName: map['fn'] as String? ?? '',
        toName: map['tn'] as String? ?? '',
        amount: (map['a'] as num).toInt(),
        note: map['n'] as String? ?? '',
        ts: (map['ts'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      return null;
    }
  }

  bool _applyTx(BankTransaction tx) {
    if (_appliedTxIds.contains(tx.id)) return false;

    if (tx.toId != null && _findPlayer(tx.toId) == null) {
      _players.add(PlayerCard(
        id: tx.toId!,
        name: tx.toName.isEmpty ? tx.toId! : tx.toName,
        balance: _startBalance,
        colorValue: _palette[_players.length % _palette.length],
      ));
    }
    if (tx.fromId != null && _findPlayer(tx.fromId) == null) {
      _players.add(PlayerCard(
        id: tx.fromId!,
        name: tx.fromName.isEmpty ? tx.fromId! : tx.fromName,
        balance: _startBalance,
        colorValue: _palette[_players.length % _palette.length],
      ));
    }

    if (tx.type == TxType.credit) {
      final to = _findPlayer(tx.toId);
      if (to != null) to.balance += tx.amount;
    } else if (tx.type == TxType.debit) {
      final from = _findPlayer(tx.fromId);
      if (from != null) from.balance -= tx.amount;
    } else {
      final from = _findPlayer(tx.fromId);
      final to = _findPlayer(tx.toId);
      if (from != null) from.balance -= tx.amount;
      if (to != null) to.balance += tx.amount;
    }

    _txs.insert(0, tx);
    _appliedTxIds.add(tx.id);
    return true;
  }

  void _handleScannedCode(String raw) {
    final text = raw.trim();
    if (text.startsWith('MPCARD:')) {
      final parts = text.split(':');
      if (parts.length >= 2) {
        final id = parts[1].trim();
        final name = parts.length >= 3 ? Uri.decodeComponent(parts[2]) : 'Игрок';
        final colorVal = parts.length >= 4 ? (int.tryParse(parts[3]) ?? _palette[0]) : _palette[0];
        final bal = parts.length >= 5 ? (int.tryParse(parts[4]) ?? _startBalance) : _startBalance;

        PlayerCard? p = _findPlayer(id);
        if (p == null) {
          p = PlayerCard(id: id, name: name, balance: bal, colorValue: colorVal);
          _players.add(p);
        }
        setState(() {
          _primaryPlayerId = p!.id;
          _activePlayerCardId = p.id;
        });
        _saveData();
        _showSnack('Карта считана по QR: ${p.name} (${_fmt(p.balance)} $_currency)');
        return;
      }
    }

    if (text.startsWith('MPTX:')) {
      final tx = _decodeTxPayload(text);
      if (tx == null) {
        _showSnack('Неверный формат QR-чека', isError: true);
        return;
      }
      final ok = _applyTx(tx);
      if (ok) {
        setState(() {});
        _saveData();
        _showSnack('QR-чек применён, баланс обновлён');
      } else {
        _showSnack('Этот QR-чек уже был применён ранее', isError: true);
      }
      return;
    }

    _showSnack('Код не распознан. Нужен MPCARD:... или MPTX:...', isError: true);
  }

  Future<void> _openQrScanner({required String title}) async {
    final code = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => _QrScannerSheet(title: title),
    );
    if (code != null && code.trim().isNotEmpty) {
      _handleScannedCode(code);
    }
  }

  void _showReceiptDialog(BankTransaction tx) {
    final code = _encodeTxPayload(tx);
    final summary = tx.type == TxType.credit
        ? 'Начисление: +${_fmt(tx.amount)} $_currency'
        : tx.type == TxType.debit
            ? 'Списание: −${_fmt(tx.amount)} $_currency'
            : 'Перевод: ${_fmt(tx.amount)} $_currency';
    final sub = '${tx.fromName} → ${tx.toName}${tx.note.isNotEmpty ? ' · ${tx.note}' : ''}';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.receipt_long, color: Color(0xFF34D399)),
            SizedBox(width: 8),
            Text('QR-чек операции', style: TextStyle(fontSize: 17)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(summary, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(sub, style: const TextStyle(fontSize: 12, color: Colors.white70)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: QrImageView(data: code, size: 195),
            ),
            const SizedBox(height: 12),
            Text(
              'Игрок на другом телефоне может отсканировать этот чек, чтобы обновить баланс.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: Colors.white54),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              _showSnack('Код чека скопирован');
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Код'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Готово'),
          ),
        ],
      ),
    );
  }

  String _extractTagUid(NfcTag tag) {
    final data = tag.data;
    final candidates = [
      data['nfca']?['identifier'],
      data['mifareclassic']?['identifier'],
      data['mifareultralight']?['identifier'],
      data['ndef']?['identifier'],
      data['isodep']?['identifier'],
      data['nfcb']?['identifier'],
      data['nfcf']?['identifier'],
      data['nfcv']?['identifier'],
    ];
    for (final c in candidates) {
      if (c is List) {
        return c.map((b) => (b as int).toRadixString(16).padLeft(2, '0')).join(':').toUpperCase();
      }
    }
    return 'TAG-${DateTime.now().millisecondsSinceEpoch}';
  }

  Future<void> _scanNfcCard({bool bindToSelected = false}) async {
    if (!_nfcAvailable) {
      _showSnack('NFC недоступен на этом устройстве — используйте QR-код', isError: true);
      return;
    }
    if (_nfcBusy) return;

    setState(() => _nfcBusy = true);
    _showSnack(bindToSelected
        ? 'Приложите NFC-карту для привязки к игроку...'
        : 'Приложите NFC-карту игрока к телефону...');

    try {
      await NfcManager.instance.startSession(
        alertMessage: bindToSelected
            ? 'Поднесите NFC-карту для привязки к игроку'
            : 'Поднесите NFC-карту игрока к смартфону',
        onDiscovered: (NfcTag tag) async {
          try {
            final uid = _extractTagUid(tag);
            String? cardIdFromNdef;

            final ndef = Ndef.from(tag);
            if (ndef != null && ndef.cachedMessage != null) {
              for (final rec in ndef.cachedMessage!.records) {
                final text = utf8.decode(rec.payload, allowMalformed: true);
                if (text.contains('MPCARD:')) {
                  final idx = text.indexOf('MPCARD:');
                  final part = text.substring(idx + 7).split(':').first.trim();
                  if (part.isNotEmpty) cardIdFromNdef = part;
                }
              }
            }

            if (bindToSelected) {
              final target = _findPlayer(_primaryPlayerId);
              if (target != null) {
                target.nfcUid = uid;
                if (ndef != null && ndef.isWritable) {
                  final msg = NdefMessage([
                    NdefRecord.createText('MPCARD:${target.id}'),
                  ]);
                  await ndef.write(msg);
                }
                await _saveData();
                if (mounted) {
                  setState(() {});
                  _showSnack('NFC-метка $uid привязана к ${target.name}');
                }
              }
            } else {
              PlayerCard? found;
              for (final p in _players) {
                if (p.nfcUid == uid || (cardIdFromNdef != null && p.id == cardIdFromNdef)) {
                  found = p;
                  break;
                }
              }
              if (mounted) {
                if (found != null) {
                  setState(() {
                    _primaryPlayerId = found!.id;
                    _activePlayerCardId = found.id;
                  });
                  _showSnack('Считана NFC-карта: ${found.name} (${_fmt(found.balance)} $_currency)');
                } else {
                  _showSnack('Неизвестная метка ($uid). Выберите игрока и нажмите «Привязать NFC».', isError: true);
                }
              }
            }
          } catch (e) {
            if (mounted) _showSnack('Ошибка чтения NFC: $e', isError: true);
          } finally {
            await NfcManager.instance.stopSession();
            if (mounted) setState(() => _nfcBusy = false);
          }
        },
        onError: (err) async {
          if (mounted) {
            setState(() => _nfcBusy = false);
            _showSnack('NFC-сессия завершена: ${err.message}', isError: true);
          }
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() => _nfcBusy = false);
        _showSnack('Не удалось запустить NFC: $e', isError: true);
      }
    }
  }

  void _executeTx() {
    final amount = int.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (amount <= 0) {
      _showSnack('Введите сумму больше 0', isError: true);
      return;
    }
    final p1 = _findPlayer(_primaryPlayerId);
    final p2 = _findPlayer(_secondaryPlayerId);
    if (p1 == null) return;
    if (_txType == TxType.transfer && (p2 == null || p1.id == p2.id)) {
      _showSnack('Выберите двух разных игроков для перевода', isError: true);
      return;
    }

    final note = _noteCtrl.text.trim();
    final tx = BankTransaction(
      id: 'TX-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}',
      type: _txType,
      fromId: _txType == TxType.credit ? null : p1.id,
      toId: _txType == TxType.debit ? null : (_txType == TxType.transfer ? p2!.id : p1.id),
      fromName: _txType == TxType.credit ? 'Банк' : p1.name,
      toName: _txType == TxType.debit ? 'Банк' : (_txType == TxType.transfer ? p2!.name : p1.name),
      amount: amount,
      note: note,
      ts: DateTime.now().millisecondsSinceEpoch,
    );

    setState(() {
      _applyTx(tx);
      _amountCtrl.clear();
      _noteCtrl.clear();
    });
    _saveData();
    _showReceiptDialog(tx);
  }

  void _undoLast() {
    if (_txs.isEmpty) return;
    final tx = _txs.removeAt(0);
    _appliedTxIds.remove(tx.id);
    setState(() {
      if (tx.type == TxType.credit) {
        final to = _findPlayer(tx.toId);
        if (to != null) to.balance -= tx.amount;
      } else if (tx.type == TxType.debit) {
        final from = _findPlayer(tx.fromId);
        if (from != null) from.balance += tx.amount;
      } else {
        final from = _findPlayer(tx.fromId);
        final to = _findPlayer(tx.toId);
        if (from != null) from.balance += tx.amount;
        if (to != null) to.balance -= tx.amount;
      }
    });
    _saveData();
    _showSnack('Последняя операция отменена');
  }

  Future<void> _showAddPlayerDialog() async {
    final nameCtrl = TextEditingController();
    int selectedColor = _palette[_players.length % _palette.length];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Новый игрок'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Имя игрока'),
                autofocus: true,
              ),
              const SizedBox(height: 16),
              const Text('Цвет карты', style: TextStyle(fontSize: 12, color: Colors.white70)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: _palette.map((c) {
                  return GestureDetector(
                    onTap: () => setModalState(() => selectedColor = c),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: selectedColor == c ? Border.all(color: Colors.white, width: 2.5) : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final newId = 'MP-${1001 + _players.length + DateTime.now().second}';
                setState(() {
                  _players.add(PlayerCard(
                    id: newId,
                    name: name,
                    balance: _startBalance,
                    colorValue: selectedColor,
                  ));
                  _primaryPlayerId = newId;
                  _activePlayerCardId = newId;
                });
                _saveData();
                Navigator.pop(ctx);
              },
              child: const Text('Добавить'),
            ),
          ],
        ),
      ),
    );
  }

  String _fmt(int n) => _numFmt.format(n);

  void _showSnack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFF9F1239) : const Color(0xFF065F46),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text('Монополия Банк', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SegmentedButton<AppMode>(
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              ),
              segments: const [
                ButtonSegment(value: AppMode.banker, label: Text('Банкир')),
                ButtonSegment(value: AppMode.player, label: Text('Игрок')),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
          ),
        ],
      ),
      body: _mode == AppMode.banker ? _buildBankerView() : _buildPlayerView(),
    );
  }

  Widget _buildBankerView() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // NFC + QR Scanner Controls
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.contactless, color: _nfcAvailable ? const Color(0xFF34D399) : Colors.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _nfcAvailable
                            ? 'NFC и QR готовы к работе'
                            : 'NFC недоступен — используйте QR-код',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _openQrScanner(title: 'Сканировать QR-карту'),
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                        icon: const Icon(Icons.qr_code_scanner, size: 18),
                        label: const Text('Скан QR'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _nfcBusy ? null : () => _scanNfcCard(bindToSelected: false),
                        icon: const Icon(Icons.nfc, size: 18),
                        label: const Text('Скан NFC'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _nfcBusy ? null : () => _scanNfcCard(bindToSelected: true),
                  icon: const Icon(Icons.link, size: 18),
                  label: const Text('Привязать физическую NFC-карту к выбранному игроку'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Terminal Operation Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<TxType>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: TxType.credit, label: Text('Выдать')),
                    ButtonSegment(value: TxType.debit, label: Text('Списать')),
                    ButtonSegment(value: TxType.transfer, label: Text('Перевод')),
                  ],
                  selected: {_txType},
                  onSelectionChanged: (s) => setState(() => _txType = s.first),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  value: _primaryPlayerId,
                  decoration: InputDecoration(
                    labelText: _txType == TxType.credit ? 'Получатель' : 'Плательщик',
                    border: const OutlineInputBorder(),
                  ),
                  items: _players
                      .map((p) => DropdownMenuItem(
                            value: p.id,
                            child: Text('${p.name} (${_fmt(p.balance)} $_currency)'),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => _primaryPlayerId = v),
                ),
                if (_txType == TxType.transfer) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _secondaryPlayerId,
                    decoration: const InputDecoration(
                      labelText: 'Кому перевести',
                      border: OutlineInputBorder(),
                    ),
                    items: _players
                        .map((p) => DropdownMenuItem(
                              value: p.id,
                              child: Text('${p.name} (${_fmt(p.balance)} $_currency)'),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _secondaryPlayerId = v),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _amountCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    labelText: 'Сумма ($_currency)',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ActionChip(
                      label: Text('+$_goBonus круг'),
                      onPressed: () {
                        setState(() {
                          _txType = TxType.credit;
                          _amountCtrl.text = '$_goBonus';
                          _noteCtrl.text = 'Проход круга (Вперёд)';
                        });
                      },
                    ),
                    for (final q in [50, 100, 500])
                      ActionChip(
                        label: Text('$q'),
                        onPressed: () => setState(() => _amountCtrl.text = '$q'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Комментарий (аренда, налог, покупка)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _executeTx,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    backgroundColor: _txType == TxType.debit
                        ? const Color(0xFFE11D48)
                        : _txType == TxType.transfer
                            ? const Color(0xFF0284C7)
                            : const Color(0xFF10B981),
                  ),
                  icon: const Icon(Icons.check_circle),
                  label: const Text(
                    'Подтвердить и показать QR-чек',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Players Section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Игроки', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            TextButton.icon(
              onPressed: _showAddPlayerDialog,
              icon: const Icon(Icons.person_add, size: 18),
              label: const Text('Добавить'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ..._players.map((p) => Card(
              child: ListTile(
                onTap: () => setState(() => _primaryPlayerId = p.id),
                leading: CircleAvatar(
                  backgroundColor: Color(p.colorValue),
                  child: Text(p.name.substring(0, 1).toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
                ),
                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  p.nfcUid != null ? 'NFC: ${p.nfcUid} · ${p.id}' : 'QR активен · ${p.id}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Text(
                  '${_fmt(p.balance)} $_currency',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: p.balance < 0 ? const Color(0xFFFB7185) : Colors.white,
                  ),
                ),
              ),
            )),
        const SizedBox(height: 16),

        // History Section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('История', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            TextButton.icon(
              onPressed: _txs.isEmpty ? null : _undoLast,
              icon: const Icon(Icons.undo, size: 18),
              label: const Text('Отменить последнюю'),
            ),
          ],
        ),
        if (_txs.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(child: Text('Операций пока нет', style: TextStyle(color: Colors.white54))),
          )
        else
          ..._txs.take(30).map((tx) {
            final isCredit = tx.type == TxType.credit;
            final isDebit = tx.type == TxType.debit;
            final col = isCredit ? const Color(0xFF34D399) : (isDebit ? const Color(0xFFFB7185) : const Color(0xFF38BDF8));
            final sign = isCredit ? '+' : (isDebit ? '−' : '');
            return Card(
              child: ListTile(
                dense: true,
                onTap: () => _showReceiptDialog(tx),
                title: Text('${tx.fromName} → ${tx.toName}', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(tx.note.isEmpty ? DateFormat('HH:mm').format(DateTime.fromMillisecondsSinceEpoch(tx.ts)) : tx.note),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$sign${_fmt(tx.amount)} $_currency', style: TextStyle(fontWeight: FontWeight.w800, color: col)),
                    const SizedBox(width: 8),
                    const Icon(Icons.qr_code, size: 18, color: Colors.white54),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildPlayerView() {
    final player = _findPlayer(_activePlayerCardId) ?? _players.first;
    final mine = _txs.where((t) => t.fromId == player.id || t.toId == player.id).toList();
    final qrPayload = _encodeCardPayload(player);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<String>(
          value: player.id,
          decoration: const InputDecoration(labelText: 'Выберите свою карту', border: OutlineInputBorder()),
          items: _players
              .map((p) => DropdownMenuItem(value: p.id, child: Text('${p.name} (${p.id})')))
              .toList(),
          onChanged: (v) => setState(() => _activePlayerCardId = v),
        ),
        const SizedBox(height: 16),

        // Metallic Card
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(player.colorValue), const Color(0xFF0F172A)],
            ),
            boxShadow: [BoxShadow(color: Color(player.colorValue).withOpacity(0.35), blurRadius: 20, offset: const Offset(0, 10))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    player.nfcUid != null ? 'NFC + QR АКТИВНЫ' : 'QR-КАРТА ИГРОКА',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.5, color: Colors.white70),
                  ),
                  const Icon(Icons.contactless, color: Colors.white70),
                ],
              ),
              const SizedBox(height: 26),
              const Text('Баланс', style: TextStyle(fontSize: 12, color: Colors.white70)),
              Text(
                '${_fmt(player.balance)} $_currency',
                style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(player.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
                  Text(player.id, style: const TextStyle(fontFamily: 'monospace', color: Colors.white70)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Player Scan Receipt Action
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _openQrScanner(title: 'Сканировать QR-чек банкира'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  backgroundColor: const Color(0xFF0284C7),
                ),
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Скан QR-чека'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: qrPayload));
                _showSnack('Код карты скопирован');
              },
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14)),
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Код'),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // QR Code Display
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Text('Покажите этот QR-код банкиру', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                  child: QrImageView(
                    data: qrPayload,
                    size: 185,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        const Text('Мои операции', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        if (mine.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(child: Text('Операций по карте пока нет', style: TextStyle(color: Colors.white54))),
          )
        else
          ...mine.map((tx) {
            final isIn = tx.toId == player.id;
            return Card(
              child: ListTile(
                dense: true,
                title: Text('${tx.fromName} → ${tx.toName}'),
                subtitle: Text(tx.note.isEmpty ? DateFormat('HH:mm').format(DateTime.fromMillisecondsSinceEpoch(tx.ts)) : tx.note),
                trailing: Text(
                  '${isIn ? '+' : '−'}${_fmt(tx.amount)} $_currency',
                  style: TextStyle(fontWeight: FontWeight.w800, color: isIn ? const Color(0xFF34D399) : const Color(0xFFFB7185)),
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _QrScannerSheet extends StatefulWidget {
  final String title;
  const _QrScannerSheet({required this.title});

  @override
  State<_QrScannerSheet> createState() => _QrScannerSheetState();
}

class _QrScannerSheetState extends State<_QrScannerSheet> {
  final _manualCtrl = TextEditingController();
  bool _handled = false;

  @override
  void dispose() {
    _manualCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 240,
              child: MobileScanner(
                onDetect: (capture) {
                  if (_handled) return;
                  for (final barcode in capture.barcodes) {
                    final val = barcode.rawValue;
                    if (val != null && val.trim().isNotEmpty) {
                      _handled = true;
                      Navigator.pop(context, val);
                      break;
                    }
                  }
                },
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _manualCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Или вставьте код (MPCARD:... / MPTX:...)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  final v = _manualCtrl.text.trim();
                  if (v.isNotEmpty) Navigator.pop(context, v);
                },
                child: const Text('ОК'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

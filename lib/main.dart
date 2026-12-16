import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'firebase_options.dart';

const _fondo = Color(0xFFF2EFE6);
const _tinta = Color(0xFF1B1B1B);
const _acento = Color(0xFFD2541B);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Acelerometro en vivo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: _fondo,
        colorScheme: ColorScheme.fromSeed(seedColor: _acento, surface: _fondo),
        appBarTheme: const AppBarTheme(
          backgroundColor: _tinta,
          foregroundColor: _fondo,
          elevation: 0,
        ),
      ),
      home: const PantallaAcelerometro(),
    );
  }
}

class PantallaAcelerometro extends StatefulWidget {
  const PantallaAcelerometro({super.key});

  @override
  State<PantallaAcelerometro> createState() => _PantallaAcelerometroState();
}

class _PantallaAcelerometroState extends State<PantallaAcelerometro> {
  // Documento unico que se actualiza continuamente (dentro de `lecturas`,
  // que es la coleccion abierta en las reglas).
  final _doc = FirebaseFirestore.instance
      .collection('lecturas')
      .doc('acelerometro_en_vivo');

  StreamSubscription<AccelerometerEvent>? _sub;
  List<double> _local = [0, 0, 0];
  DateTime _ultimoEnvio = DateTime.fromMillisecondsSinceEpoch(0);
  bool _enviando = true;
  String? _error;
  int _envios = 0;
  int _sacudidas = 0;
  DateTime _ultimaSacudida = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _sub = accelerometerEventStream().listen(
      _alLeer,
      onError: (e) => setState(() => _error = 'Sensor no disponible: $e'),
    );
  }

  void _alLeer(AccelerometerEvent e) {
    if (!mounted) return;
    setState(() => _local = [e.x, e.y, e.z]);

    final ahora = DateTime.now();

    // Sacudida: la fuerza total supera bastante la gravedad (9.8).
    final fuerza = sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
    if (fuerza > 25 &&
        ahora.difference(_ultimaSacudida) > const Duration(milliseconds: 600)) {
      _ultimaSacudida = ahora;
      _sacudidas++;
      FirebaseFirestore.instance.collection('lecturas').add({
        'evento': 'sacudida',
        'x': e.x,
        'y': e.y,
        'z': e.z,
        'fuerza': fuerza,
        'creado': FieldValue.serverTimestamp(),
      }).catchError((Object err) {
        if (mounted) setState(() => _error = 'Firebase: $err');
        return _doc.parent.doc();
      });
      _doc.set({'sacudidas': _sacudidas}, SetOptions(merge: true));
    }

    if (!_enviando ||
        ahora.difference(_ultimoEnvio) < const Duration(milliseconds: 300)) {
      return;
    }
    _ultimoEnvio = ahora;
    _doc.set({
      'x': e.x,
      'y': e.y,
      'z': e.z,
      'actualizado': FieldValue.serverTimestamp(),
    }).then((_) {
      if (mounted) setState(() => _envios++);
    }).catchError((Object err) {
      if (mounted) setState(() => _error = 'Firebase: $err');
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'ACELEROMETRO EN VIVO',
          style: TextStyle(
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
            letterSpacing: 1,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _Titulo('SENSOR DEL CELULAR'),
          _Caja(
            titulo: 'Acelerometro',
            unidad: 'm/s2',
            x: _local[0],
            y: _local[1],
            z: _local[2],
          ),
          const SizedBox(height: 16),
          const _Titulo('LO QUE RECIBE FIREBASE'),
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: _doc.snapshots(),
            builder: (context, snap) {
              if (snap.hasError) {
                return Text('Error de Firebase: ${snap.error}');
              }
              final d = snap.data?.data();
              if (d == null) {
                return const Text('Esperando el primer dato...');
              }
              double n(dynamic v) => ((v as num?) ?? 0).toDouble();
              return _Caja(
                titulo: 'Firestore (lecturas/acelerometro_en_vivo)',
                unidad: 'm/s2',
                x: n(d['x']),
                y: n(d['y']),
                z: n(d['z']),
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            'Envios a Firebase: $_envios   Sacudidas: $_sacudidas',
            style: const TextStyle(fontFamily: 'monospace'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          const SizedBox(height: 16),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: () => setState(() => _enviando = !_enviando),
              style: FilledButton.styleFrom(
                backgroundColor: _enviando ? _tinta : _acento,
                foregroundColor: Colors.white,
                shape: const RoundedRectangleBorder(),
              ),
              child: Text(
                _enviando ? 'PAUSAR ENVIO' : 'REANUDAR ENVIO',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        texto,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontWeight: FontWeight.bold,
          color: _acento,
          letterSpacing: 1.5,
        ),
      ),
    );
  }
}

class _Caja extends StatelessWidget {
  const _Caja({
    required this.titulo,
    required this.unidad,
    required this.x,
    required this.y,
    required this.z,
  });

  final String titulo;
  final String unidad;
  final double x, y, z;

  @override
  Widget build(BuildContext context) {
    final valores = [x, y, z];
    const ejes = ['X', 'Y', 'Z'];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _tinta, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(titulo,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15)),
              ),
              Text(unidad, style: const TextStyle(fontFamily: 'monospace')),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: Text(
                    '${ejes[i]}  ${valores[i].toStringAsFixed(2)}',
                    style: const TextStyle(fontFamily: 'monospace'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

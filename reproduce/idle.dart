import 'dart:io';
import 'package:kazenlo/clash_api.dart';

Future<void> main(List<String> args) async {
  final dir = await Directory.systemTemp.createTemp('kzidle');
  final config = File('${dir.path}/idle.yaml');
  final stop = File('${dir.path}/stop');
  final port = await ServerSocket.bind('127.0.0.1', 0);
  final number = port.port;
  await port.close();
  await config.writeAsString(
    'mixed-port: 0\nexternal-controller: 127.0.0.1:$number\nmode: rule\nrules: [MATCH,DIRECT]\n',
  );
  final proc = await Process.start(
    File(args.single).absolute.path,
    [config.path],
    environment: {'AVENROUTE_STOP_FILE': stop.path},
  );
  final api = ClashApiClient('http://127.0.0.1:$number');
  try {
    await Future<void>.delayed(const Duration(seconds: 2));
    final watch = Stopwatch()..start();
    var polls = 0;
    while (watch.elapsed.inSeconds < 600) {
      await api.getConnections();
      polls++;
      await Future<void>.delayed(const Duration(seconds: 4));
    }
    final result = await Process.run('netstat', ['-ano', '-p', 'tcp']);
    final count = result.stdout
        .toString()
        .split('\n')
        .where(
          (line) =>
              line.contains('127.0.0.1:$number ') && line.contains('TIME_WAIT'),
        )
        .length;
    stdout.writeln('seconds=${watch.elapsed.inSeconds}, polls=$polls, TIME_WAIT=$count');
  } finally {
    api.dispose();
    await stop.create();
    await proc.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        proc.kill();
        return -1;
      },
    );
    await dir.delete(recursive: true);
  }
}

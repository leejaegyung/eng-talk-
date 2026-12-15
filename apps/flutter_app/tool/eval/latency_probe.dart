// How fast does a conversation reply start on the ChatGPT plan?
//   dart run tool/eval/latency_probe.dart
// Times the first text token and the whole reply per model and reasoning
// effort. Prints only model ids, settings, HTTP status and timings.
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:speaking_coach/data/providers/chatgpt/chatgpt_plan_client.dart';
import 'package:speaking_coach/data/providers/chatgpt/provider_catalog.dart';

import 'backend.dart';

const _instructions =
    'You are a friendly English speaking coach. Reply in 1-2 short '
    'sentences and end with one question.';
const _input = [
  {'role': 'assistant', 'content': 'Hi! What did you do last weekend?'},
  {'role': 'user', 'content': 'I go to the park with my friend and we play badminton.'},
];

Future<void> main(List<String> args) async {
  final auth = evalAuth();
  final client = ChatGptPlanClient(accessToken: auth.accessToken);
  final models = await client.planModels();
  final chosen = selectChatGptPlanModel(models);
  stdout.writeln('chosen: $chosen');
  stdout.writeln(
    'listed: ${[for (final m in models) if (m.listed && m.supportedInApi) m.slug].join(', ')}',
  );
  final runs = int.tryParse(Platform.environment['RUNS'] ?? '') ?? 3;
  final targets = args.isEmpty ? [chosen] : args;
  final http.Client h = http.Client();
  for (final model in targets) {
    for (final effort in ['low', 'minimal', 'none', null]) {
      final first = <int>[];
      final total = <int>[];
      String? fail;
      for (var i = 0; i < runs; i++) {
        final token = await auth.accessToken();
        final req = http.Request('POST', Uri.parse('https://api.openai.com/v1/responses'))
          ..headers.addAll({
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          })
          ..body = jsonEncode({
            'model': model,
            'instructions': _instructions,
            'input': _input,
            'stream': true,
            'store': false,
            'reasoning': ?(effort == null ? null : {'effort': effort}),
          });
        final sw = Stopwatch()..start();
        final res = await h.send(req);
        if (res.statusCode != 200) {
          final body = await res.stream.bytesToString();
          final code = RegExp(r'"code":\s*"([^"]+)"').firstMatch(body)?[1] ??
              RegExp(r'"message":\s*"([^"]{0,120})').firstMatch(body)?[1];
          fail = '${res.statusCode} $code';
          break;
        }
        int? firstMs;
        await for (final line in res.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
          if (firstMs == null && line.contains('response.output_text.delta')) {
            firstMs = sw.elapsedMilliseconds;
          }
        }
        first.add(firstMs ?? -1);
        total.add(sw.elapsedMilliseconds);
      }
      stdout.writeln(
        '$model effort=${effort ?? "(default)"}: '
        '${fail ?? "first ${first.join("/")} ms · total ${total.join("/")} ms"}',
      );
    }
  }
  h.close();
  client.close();
}

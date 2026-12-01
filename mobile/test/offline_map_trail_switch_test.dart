import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eurotrex/features/trails/presentation/selected_trail.dart';
import 'package:eurotrex/features/map/presentation/offline_map_controller.dart';
import 'package:eurotrex/features/map/data/offline_map_repository.dart';
import 'package:eurotrex/features/map/domain/offline_map_state.dart';

class _TrailOfflineRepository extends OfflineMapRepository {
  _TrailOfflineRepository(String id) : super(trailId: id);

  @override
  Future<OfflineMapState> readStatus() async => OfflineMapState.ready(
    completedBytes: trailId == 'cyprus-e4' ? 4096 : 8192,
  );
}

class _TrailPicker extends ConsumerWidget {
  const _TrailPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: Column(
      children: [
        for (final id in ['cyprus-e4', 'germany-e4'])
          TextButton(
            onPressed: () =>
                ref.read(selectedTrailIdProvider.notifier).select(id),
            child: Text(id),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => Consumer(
                builder: (_, ref, _) {
                  final status = ref.watch(offlineMapProvider);
                  return Scaffold(
                    appBar: AppBar(),
                    body: Text(
                      status.when(
                        data: (value) => '${value.completedBytes} bytes',
                        error: (error, _) => '$error',
                        loading: () => 'Loading',
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          child: const Text('Open offline map controls'),
        ),
      ],
    ),
  );
}

void main() {
  testWidgets(
    'reopening offline controls after switching trails refreshes safely',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlineMapRepositoryProvider.overrideWith(
              (ref) =>
                  _TrailOfflineRepository(ref.watch(selectedTrailIdProvider)),
            ),
          ],
          child: const MaterialApp(home: _TrailPicker()),
        ),
      );
      for (final id in ['cyprus-e4', 'germany-e4', 'cyprus-e4']) {
        await tester.tap(find.text(id));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open offline map controls'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.text(id == 'cyprus-e4' ? '4096 bytes' : '8192 bytes'),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    },
  );
}

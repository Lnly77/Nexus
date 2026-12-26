import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/services/ai_tools.dart';

void main() {
  test('MCP tool contract is explicitly versioned', () {
    expect(AiTools.contractVersion, '1.0.0');
  });

  test('v1 tools keep their names, input properties and required arguments',
      () {
    const v1 = <String, ({Set<String> properties, Set<String> required})>{
      'search_notes': (properties: {'query', 'kind', 'limit'}, required: {}),
      'get_note': (properties: {'id'}, required: {'id'}),
      'list_classes': (properties: {}, required: {}),
      'list_kinds': (properties: {}, required: {}),
      'upcoming': (properties: {'days'}, required: {}),
      'create_note': (
        properties: {
          'title',
          'body',
          'class',
          'kind',
          'event_at',
          'repeat',
          'fields'
        },
        required: {'title'}
      ),
      'update_note': (
        properties: {
          'id',
          'title',
          'body',
          'class',
          'kind',
          'status',
          'event_at',
          'repeat',
          'fields',
          'keywords'
        },
        required: {'id'}
      ),
      'complete_note': (properties: {'id'}, required: {'id'}),
      'create_class': (properties: {'name', 'parent'}, required: {'name'}),
      'link_notes': (
        properties: {'from', 'to', 'kind'},
        required: {'from', 'to'}
      ),
    };
    final specs = {for (final spec in AiTools.specs) spec.name: spec};

    expect(specs.length, AiTools.specs.length);
    expect(specs.keys, containsAll(v1.keys));
    for (final entry in v1.entries) {
      final spec = specs[entry.key]!;
      final schema = spec.toJson()['inputSchema'] as Map<String, Object?>;
      final properties = schema['properties'] as Map<String, Object?>;
      final required = (schema['required'] as List? ?? const []).cast<String>();
      expect(properties.keys, containsAll(entry.value.properties),
          reason: '${entry.key} input properties are part of v1');
      expect(required, containsAll(entry.value.required),
          reason: '${entry.key} required inputs are part of v1');
    }
  });
}

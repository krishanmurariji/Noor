import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/search_provider.dart';
import 'noor_stage_scope.dart';
import 'search_screen.dart';

/// Opens Search with [query] already searched.
void openSearchFor(BuildContext context, String query) {
  ProviderScope.containerOf(context, listen: false)
      .read(searchProvider.notifier)
      .search(query);
  Navigator.of(context).push(MaterialPageRoute(
      settings: NoorPage.search.route,
      builder: (_) => NoorOldPage(child: SearchPage(initialQuery: query))));
}

// The frame of a tab: its large title with the connection under it, the card of a lost connection, and its groups.
import 'package:flutter/material.dart';

import 'link.dart';
import 'link_view.dart';
import 'ui.dart';

class TabPage extends StatelessWidget {
  const TabPage({super.key, required this.link, required this.header, required this.children});

  final PcLink link;
  final Widget header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        edgeOffset: MediaQuery.paddingOf(context).top + LargeHeader.tall,
        onRefresh: () => link.poll(force: true),
        child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), slivers: [
          header,
          SliverToBoxAdapter(child: LinkCard(link: link)),
          // A few groups: built whole. Without the PC, each control turns itself off; what can be read or opened stays.
          SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
        ]),
      );
}

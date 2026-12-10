import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class CustomNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const CustomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme   = Theme.of(context).colorScheme;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.primary,
        borderRadius: const BorderRadius.only(
          topLeft:  Radius.circular(24),
          topRight: Radius.circular(24),
        ),
        boxShadow: [
          BoxShadow(
            color:      Colors.black.withValues(alpha: 0.15),
            blurRadius: 16,
            offset:     const Offset(0, -4),
          ),
        ],
      ),
      padding: EdgeInsets.only(
        top:    12,
        left:   8,
        right:  8,
        bottom: bottomPadding + 12,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _NavItem(
            icon:         Icons.location_on,
            label:        'Map',
            index:        0,
            currentIndex: currentIndex,
            onTap:        onTap,
          ),
          _NavItem(
            icon:         Icons.auto_awesome,
            label:        'AI',
            index:        1,
            currentIndex: currentIndex,
            onTap:        onTap,
          ),
          _NavItem(
            icon:         LucideIcons.footprints,
            label:        'SafeWalk',
            index:        2,
            currentIndex: currentIndex,
            onTap:        onTap,
          ),
          _NavItem(
            icon:         Icons.report,
            label:        'Report',
            index:        3,
            currentIndex: currentIndex,
            onTap:        onTap,
          ),
          _NavItem(
            icon:         Icons.person,
            label:        'Profile',
            index:        4,
            currentIndex: currentIndex,
            onTap:        onTap,
          ),
        ],
      ),
    );
  }
}

// ── Single Nav Item with full animations ───────────────────────────────────

class _NavItem extends StatefulWidget {
  final IconData         icon;
  final String           label;
  final int              index;
  final int              currentIndex;
  final ValueChanged<int> onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.index,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  // ── Animations ─────────────────────────────────────────────
  late Animation<double> _scaleAnim;   // icon bounce
  late Animation<double> _fadeAnim;    // label fade in/out
  late Animation<double> _pillAnim;    // pill width expand/collapse
  late Animation<double> _iconSlide;   // icon slides up when selected

  bool get _isSelected => widget.currentIndex == widget.index;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync:    this,
      duration: const Duration(milliseconds: 350),
    );

    _scaleAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 1.3)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.3, end: 1.0)
            .chain(CurveTween(curve: Curves.elasticOut)),
        weight: 60,
      ),
    ]).animate(_controller);

    _fadeAnim = CurvedAnimation(
      parent: _controller,
      curve:  const Interval(0.3, 1.0, curve: Curves.easeIn),
    );

    _pillAnim = CurvedAnimation(
      parent: _controller,
      curve:  Curves.easeInOutCubic,
    );

    _iconSlide = Tween<double>(begin: 0, end: -4).animate(
      CurvedAnimation(
        parent: _controller,
        curve:  Curves.easeOutCubic,
      ),
    );

    // Set initial state without animation
    if (_isSelected) _controller.value = 1.0;
  }

  @override
  void didUpdateWidget(_NavItem oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (_isSelected && !_controller.isCompleted) {
      _controller.forward(); // ✅ animate IN when selected
    } else if (!_isSelected && _controller.value > 0) {
      _controller.reverse(); // ✅ animate OUT when deselected
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color       = colorScheme.onPrimary;

    return GestureDetector(
      onTap: () => widget.onTap(widget.index),
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [

              // ── Pill container ───────────────────────────────
              Container(
                height: 36,
                padding: EdgeInsets.symmetric(
                  // ✅ pill expands horizontally when selected
                  horizontal: 8 + (_pillAnim.value * 12),
                ),
                decoration: BoxDecoration(
                  color: color.withValues(
                    alpha: _pillAnim.value * 0.18,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Transform.translate(
                  // ✅ icon slides up slightly when selected
                  offset: Offset(0, _iconSlide.value),
                  child: Transform.scale(
                    // ✅ icon bounces on selection
                    scale: _scaleAnim.value,
                    child: Icon(
                      widget.icon,
                      size:  24,
                      color: color.withValues(
                        alpha: 0.5 + (_pillAnim.value * 0.5),
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 4),

              // ── Label fades + slides in ──────────────────────
              SizedBox(
                height: 14,
                child: FadeTransition(
                  opacity: _fadeAnim,
                  child: SlideTransition(
                    // ✅ label slides up from below when selected
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.5),
                      end:   Offset.zero,
                    ).animate(CurvedAnimation(
                      parent: _controller,
                      curve:  Curves.easeOutCubic,
                    )),
                    child: Text(
                      widget.label,
                      style: TextStyle(
                        color:      color,
                        fontSize:   11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
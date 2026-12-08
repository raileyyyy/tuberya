import 'package:flutter/material.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../routes/app_routes.dart';
import '../../../services/onboarding_service.dart';
import '../../../shared/widgets/custom_button.dart';

class _OnboardingSlide {
  final IconData icon;
  final String title;
  final String description;

  const _OnboardingSlide({
    required this.icon,
    required this.title,
    required this.description,
  });
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pageController = PageController();
  int _currentPage = 0;

  static const _slides = [
    _OnboardingSlide(
      icon: Icons.sensors,
      title: 'Monitor Your Pipeline',
      description:
          'Flow, pressure, and vibration sensors watch your water pipe around the clock.',
    ),
    _OnboardingSlide(
      icon: Icons.my_location,
      title: 'Locate Leaks Faster',
      description:
          'TDOA localization narrows a leak down to the segment between two sensors.',
    ),
    _OnboardingSlide(
      icon: Icons.notifications_active_outlined,
      title: 'Get Notified Instantly',
      description:
          'Receive alerts the moment a condition looks suspect or a leak is confirmed.',
    ),
  ];

  Future<void> _finishOnboarding() async {
    await OnboardingService.markOnboardingComplete();
    if (!mounted) return;
    Navigator.pushReplacementNamed(context, AppRoutes.login);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLastPage = _currentPage == _slides.length - 1;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: TextButton(
                  onPressed: _finishOnboarding,
                  child: const Text('Skip'),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _slides.length,
                onPageChanged: (index) => setState(() => _currentPage = index),
                itemBuilder: (context, index) {
                  final slide = _slides[index];
                  return LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 16,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 140,
                                height: 140,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: ThemeColors.getPrimary(
                                    context,
                                  ).withValues(alpha: 0.12),
                                ),
                                child: Icon(
                                  slide.icon,
                                  size: 64,
                                  color: ThemeColors.getPrimary(context),
                                ),
                              ),
                              const SizedBox(height: 32),
                              Text(
                                slide.title,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.displaySmall,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                slide.description,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: ThemeColors.getTextSecondary(context),
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_slides.length, (index) {
                final isActive = index == _currentPage;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: isActive ? 24 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: isActive
                        ? ThemeColors.getPrimary(context)
                        : ThemeColors.getBorderColor(context),
                    borderRadius: BorderRadius.circular(4),
                  ),
                );
              }),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: CustomButton(
                label: isLastPage ? 'Get started' : 'Next',
                onPressed: () {
                  if (isLastPage) {
                    _finishOnboarding();
                  } else {
                    _pageController.nextPage(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeInOut,
                    );
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../data/repository.dart';
import 'galaxy_page.dart';
import 'theme.dart';

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({
    super.key,
    required this.repo,
    required this.onComplete,
  });

  final Repository repo;
  final Future<void> Function() onComplete;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  static const _lastPage = 2;
  final _controller = PageController();
  var _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<_OnboardingSlide> _slides(String language) {
    return switch (language) {
      'en' => const [
          _OnboardingSlide(
            Icons.hub_outlined,
            'Everything has a place',
            'Keep notes, tasks and events together in your personal knowledge map.',
          ),
          _OnboardingSlide(
            Icons.account_tree_outlined,
            'See how ideas connect',
            'Group information into classes and follow the links between notes.',
          ),
          _OnboardingSlide(
            Icons.lock_outline_rounded,
            'Your data stays yours',
            'Your database is stored locally. Protect individual classes whenever you need to.',
          ),
        ],
      'pl' => const [
          _OnboardingSlide(
            Icons.hub_outlined,
            'Wszystko ma swoje miejsce',
            'Notatki, zadania i wydarzenia spotykają się na Twojej mapie wiedzy.',
          ),
          _OnboardingSlide(
            Icons.account_tree_outlined,
            'Odkrywaj powiązania',
            'Grupuj informacje w klasy i śledź powiązania między notatkami.',
          ),
          _OnboardingSlide(
            Icons.lock_outline_rounded,
            'Twoje dane należą do Ciebie',
            'Baza jest przechowywana lokalnie. W razie potrzeby chroń wybrane klasy.',
          ),
        ],
      _ => const [
          _OnboardingSlide(
            Icons.hub_outlined,
            'Всё важное на своём месте',
            'Заметки, задачи и события собраны в твоей личной карте знаний.',
          ),
          _OnboardingSlide(
            Icons.account_tree_outlined,
            'Замечай связи между идеями',
            'Объединяй информацию в классы и переходи по связям между заметками.',
          ),
          _OnboardingSlide(
            Icons.lock_outline_rounded,
            'Данные остаются у тебя',
            'База хранится локально. При необходимости защити отдельные классы.',
          ),
        ],
    };
  }

  String _text(String language, String en, String ru, String pl) =>
      switch (language) {
        'en' => en,
        'pl' => pl,
        _ => ru,
      };

  Future<void> _finish() async {
    await widget.onComplete();
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => GalaxyPage(repo: widget.repo),
      ),
    );
  }

  Future<void> _next({required bool reduceMotion}) async {
    if (_page == _lastPage) {
      await _finish();
      return;
    }
    final nextPage = _page + 1;
    if (reduceMotion) {
      _controller.jumpToPage(nextPage);
    } else {
      await _controller.animateToPage(
        nextPage,
        duration: Motion.base,
        curve: Motion.out,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    final slides = _slides(language);
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final duration = reduceMotion ? Duration.zero : Motion.fast;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
              child: Row(
                children: [
                  const Text(
                    'NEXUS',
                    style: TextStyle(
                      color: AppColors.textDim,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 2,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _finish,
                    child: Text(_text(language, 'Skip', 'Пропустить', 'Pomiń')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                physics: reduceMotion
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                itemCount: slides.length,
                onPageChanged: (page) => setState(() => _page = page),
                itemBuilder: (context, index) {
                  final slide = slides[index];
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(32, 24, 32, 20),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (index == 0)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(28),
                            child: Image.asset(
                              'assets/branding/nexus_icon.png',
                              width: 148,
                              height: 148,
                              semanticLabel: 'Nexus',
                            ),
                          )
                        else
                          Icon(
                            slide.icon,
                            size: 112,
                            color: AppColors.accent,
                          ),
                        const SizedBox(height: 36),
                        Text(
                          slide.title,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          slide.description,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .bodyLarge
                              ?.copyWith(color: AppColors.textDim, height: 1.5),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i <= _lastPage; i++)
                  AnimatedContainer(
                    duration: duration,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: i == _page ? 22 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _page ? AppColors.accent : AppColors.line,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _next(reduceMotion: reduceMotion),
                  child: Text(
                    _page == _lastPage
                        ? _text(language, 'Get started', 'Начать', 'Zaczynamy')
                        : _text(language, 'Next', 'Далее', 'Dalej'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnboardingSlide {
  const _OnboardingSlide(this.icon, this.title, this.description);

  final IconData icon;
  final String title;
  final String description;
}

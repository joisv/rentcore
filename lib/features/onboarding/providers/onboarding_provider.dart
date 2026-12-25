import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';

class OnboardingState {
  final bool isLoading;
  final bool hasCompletedWalkthrough;
  final int wizardStep;
  final bool isChecklistDismissed;
  final bool isChecklistCompleted;

  const OnboardingState({
    this.isLoading = true,
    this.hasCompletedWalkthrough = false,
    this.wizardStep = 0,
    this.isChecklistDismissed = false,
    this.isChecklistCompleted = false,
  });

  OnboardingState copyWith({
    bool? isLoading,
    bool? hasCompletedWalkthrough,
    int? wizardStep,
    bool? isChecklistDismissed,
    bool? isChecklistCompleted,
  }) {
    return OnboardingState(
      isLoading: isLoading ?? this.isLoading,
      hasCompletedWalkthrough:
          hasCompletedWalkthrough ?? this.hasCompletedWalkthrough,
      wizardStep: wizardStep ?? this.wizardStep,
      isChecklistDismissed:
          isChecklistDismissed ?? this.isChecklistDismissed,
      isChecklistCompleted:
          isChecklistCompleted ?? this.isChecklistCompleted,
    );
  }
}

class OnboardingNotifier extends Notifier<OnboardingState> {
  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  OnboardingState build() {
    Future.microtask(() => checkStatus());
    return const OnboardingState();
  }

  Future<void> checkStatus() async {
    if (!ref.mounted) return;
    state = state.copyWith(isLoading: true);
    final user = ref.read(authProvider).user;
    final userId = user?['id']?.toString();
    final businessId = ref.read(businessProvider).activeBusinessId;

    // Check user model flag first if available, else local storage
    bool completed = false;
    if (user != null && user['has_completed_walkthrough_v1'] == true) {
      completed = true;
      await _repository.cacheWalkthroughCompleted(userId: userId);
    } else {
      if (!ref.mounted) return;
      completed = await _repository.isWalkthroughCompleted(userId: userId);
    }

    if (!ref.mounted) return;
    final draft = await _repository.loadWizardDraft(userId: userId);
    final step = draft['step'] as int? ?? 0;
    if (!ref.mounted) return;
    final dismissed = await _repository.isChecklistDismissed(businessId);
    if (!ref.mounted) return;
    final checklistCompleted = await _repository.isChecklistCompleted(
      businessId,
      userId: userId,
    );

    if (!ref.mounted) return;
    state = state.copyWith(
      isLoading: false,
      hasCompletedWalkthrough: completed,
      wizardStep: step,
      isChecklistDismissed: dismissed,
      isChecklistCompleted: checklistCompleted,
    );
  }

  Future<void> completeWalkthrough() async {
    final user = ref.read(authProvider).user;
    final userId = user?['id']?.toString();
    await _repository.completeWalkthrough(userId: userId);
    state = state.copyWith(hasCompletedWalkthrough: true);
  }

  void reset() {
    state = const OnboardingState();
  }

  Future<void> dismissChecklist(int businessId) async {
    await _repository.setChecklistDismissed(businessId, true);
    state = state.copyWith(isChecklistDismissed: true);
  }

  Future<void> markChecklistCompleted(int businessId) async {
    final userId = ref.read(authProvider).user?['id']?.toString();
    await _repository.setChecklistCompleted(businessId, true, userId: userId);
    if (!ref.mounted) return;
    state = state.copyWith(isChecklistCompleted: true);
  }
}

final onboardingProvider =
    NotifierProvider<OnboardingNotifier, OnboardingState>(
  OnboardingNotifier.new,
);

/// Alias for storeChecklistProvider
final storeChecklistProvider = onboardingProvider;

class IntroOnboardingState {
  final bool isLoading;
  final bool hasSeen;

  const IntroOnboardingState({
    this.isLoading = true,
    this.hasSeen = false,
  });
}

class IntroOnboardingNotifier extends Notifier<IntroOnboardingState> {
  @override
  IntroOnboardingState build() {
    Future.microtask(_load);
    return const IntroOnboardingState();
  }

  Future<void> _load() async {
    final seen =
        await ref.read(authRepositoryProvider).hasSeenIntroOnboarding();
    if (!ref.mounted) return;
    // Do not overwrite an in-flight markSeen() with a stale read.
    if (state.hasSeen) return;
    state = IntroOnboardingState(isLoading: false, hasSeen: seen);
  }

  Future<void> markSeen() async {
    await ref.read(authRepositoryProvider).markIntroOnboardingSeen();
    if (!ref.mounted) return;
    state = const IntroOnboardingState(isLoading: false, hasSeen: true);
  }
}

final introOnboardingProvider =
    NotifierProvider<IntroOnboardingNotifier, IntroOnboardingState>(
  IntroOnboardingNotifier.new,
);

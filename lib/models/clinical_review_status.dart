import '../first_aid_library.dart';

/// Identifies references whose clinical-review status is absent or unapproved.
bool requiresClinicalReviewWarning(Map<String, dynamic>? reference) {
  if (reference == null ||
      reference['clinicalReviewStatus'] == 'clinically_reviewed') {
    return false;
  }
  final moduleId = reference['moduleId'];
  return reference['clinicalReviewStatus'] == 'unreviewed_demo' ||
      moduleId == FirstAidLibrary.moduleId ||
      moduleId == FirstAidLibrary.emergencyModuleId;
}

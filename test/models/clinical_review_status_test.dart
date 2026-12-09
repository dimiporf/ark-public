import 'package:ark/first_aid_library.dart';
import 'package:ark/models/clinical_review_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'legacy First Aid and emergency references remain visibly unreviewed',
    () {
      expect(
        requiresClinicalReviewWarning({'moduleId': FirstAidLibrary.moduleId}),
        isTrue,
      );
      expect(
        requiresClinicalReviewWarning({
          'moduleId': FirstAidLibrary.emergencyModuleId,
        }),
        isTrue,
      );
    },
  );

  test(
    'explicit review state and unrelated sources do not show First Aid warning',
    () {
      expect(
        requiresClinicalReviewWarning({
          'moduleId': FirstAidLibrary.moduleId,
          'clinicalReviewStatus': 'clinically_reviewed',
        }),
        isFalse,
      );
      expect(
        requiresClinicalReviewWarning({'moduleId': 'ark.math.en'}),
        isFalse,
      );
      expect(requiresClinicalReviewWarning(null), isFalse);
    },
  );
}

import 'robot_verify_model.dart';
import 'suites/crosshair_history_20261217.dart';
import 'suites/baidu_embed_20261218.dart';
import 'suites/eastmoney_20261218.dart';
import 'suites/holder_num_20261218.dart';
import 'suites/tv_rating_20261218.dart';
import 'suites/subwindow_step_candle_20261218.dart';
import 'suites/tech_settings_20261220.dart';
import 'suites/baidu_panel_20261217.dart';
import 'suites/margin_20261217.dart';
import 'suites/billboard_20261217.dart';
import 'suites/baidu_all_20261217.dart';
import 'suites/chip_base_20261215.dart';
import 'suites/chip_decay_20261216.dart';
import 'suites/crawler_levels_20261216.dart';
import 'suites/display_track_extract_20261216.dart';
import 'suites/display_track_unify_20261216.dart';
import 'suites/early_dynamic_20261105.dart';
import 'suites/e2e_20261010.dart';
import 'suites/indicator_search_opt_20260930.dart';
import 'suites/jiyou_keypoint_20261001.dart';
import 'suites/kn_lines_20261203.dart';
import 'suites/kline_cache_20261216.dart';
import 'suites/pipeline_state_cache_20261221.dart';
import 'suites/k1_candle_gate_20261216.dart';
import 'suites/k0_box_edge_fx_20261217.dart';
import 'suites/open_tip_latest_frame_20261216.dart';
import 'suites/open_tip_pole_units_20261216.dart';

/// 机器人验证套件注册（suiteId 须与 ROBOT_VERIFY.md 和 session.json 一致）
Future<List<RobotVerifyPhase>> runRobotVerifySuitePhases({
  required String suiteId,
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  switch (suiteId) {
    case 'indicator_search_opt_20260930':
      return runIndicatorSearchOpt20260930Phases(
        klineRoot: klineRoot,
        runFlutterTest: !skipFlutterTest,
      );
    case kJiYouKeyPointSuiteId:
      return runJiyouKeyPointPhases(
        klineRoot: klineRoot,
        runFlutterTest: !skipFlutterTest,
      );
    case kE2e20261010SuiteId:
      return runE2e20261010Phases(
        klineRoot: klineRoot,
        runFlutterTest: !skipFlutterTest,
      );
    case kEarlyDynamic20261105SuiteId:
      return runEarlyDynamic20261105Phases(
        klineRoot: klineRoot,
        runFlutterTest: !skipFlutterTest,
      );
    case kKnLines20261203SuiteId:
      return [
        if (!skipFlutterTest)
          await runKnLinesFlutterTestPhase(klineRoot: klineRoot),
        await runKnLines20261203InProcess(klineRoot: klineRoot),
      ];
    case kChipBase20261215SuiteId:
      return runChipBase20261215Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kChipDecay20261216SuiteId:
      return runChipDecay20261216Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kCrawlerLevels20261216SuiteId:
      return runCrawlerLevels20261216Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kKlineCache20261216SuiteId:
      return runKlineCache20261216Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kPipelineStateCache20261221SuiteId:
      return runPipelineStateCache20261221Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kK1CandleGate20261216SuiteId:
      return runK1CandleGate20261216Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kOpenTipLatestFrame20261216SuiteId:
      return runOpenTipLatestFrame20261216Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kDisplayTrackExtract20261216SuiteId:
      return runDisplayTrackExtract20261216Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kOpenTipPoleUnits20261216SuiteId:
      return runOpenTipPoleUnits20261216Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kDisplayTrackUnify20261216SuiteId:
      return runDisplayTrackUnify20261216Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kK0BoxEdgeFx20261217SuiteId:
      return runK0BoxEdgeFx20261217Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kBaiduPanel20261217SuiteId:
      return runBaiduPanel20261217Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kMargin20261217SuiteId:
      return runMargin20261217Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kBillboard20261217SuiteId:
      return runBillboard20261217Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kBaiduAll20261217SuiteId:
      return runBaiduAll20261217Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kCrosshairHistory20261217SuiteId:
      return runCrosshairHistory20261217Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kBaiduEmbed20261218SuiteId:
      return runBaiduEmbed20261218Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kEastmoney20261218SuiteId:
      return runEastmoney20261218Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kHolderNum20261218SuiteId:
      return runHolderNum20261218Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kTvRating20261218SuiteId:
      return runTvRating20261218Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kTechSettings20261220SuiteId:
      return runTechSettings20261220Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    case kSubwindowStepCandle20261218SuiteId:
      return runSubwindowStepCandle20261218Phases(
        klineRoot: klineRoot,
        skipFlutterTest: skipFlutterTest,
      );
    default:
      return [
        RobotVerifyPhase(
          id: 'unknown_suite',
          ok: false,
          details: {'suiteId': suiteId},
        ),
      ];
  }
}

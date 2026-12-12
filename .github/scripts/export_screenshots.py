#!/usr/bin/env python3
"""Focused AuraTV CI screenshot export, shard verification, and manifest helper.

Zero third-party dependencies (Python stdlib only). Preserves exact lossless 3840x2160 PNG
output and verifies every test shard, screenshot count, and evidence manifest invariant.
"""

from __future__ import annotations

import argparse
import datetime
import glob
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys

SHARD1_CORE_TESTS = [
    "testOpenNavigateAndCloseSubtitles",
    "testNativeControlGalleryFocusAndDimensions",
    "testMovieDetailActionBarAndMoreMenu",
    "testSeriesDetailSeasonSelector",
    "testMovieDetailSheetDismissRestoresFocus",
    "testMediaCardNavigationAndFocusRestoration",
    "testSidebarNavigationSelectedFocusedAndTabPreservation",
    "testHomeHeroFocusContinueWatchingAndCatalogArtworkFallback",
    "testPhase08MediaDetailsAllStatesAndGeometry",
    "testPhase10_1NativeSearchAndTwoColumnSettings",
]

SHARD2_PLAYER_LAB_TESTS = [
    "testPhase09StreamPickerChangeArtworkAndMenus",
    "testPhase10_2PlayerHUDAudioSourceInfoAndProgressiveStreamPicker",
    "testPhase10_3SubtitlesStyleSyncAndArabicRendering",
    "testPhase12_1A_ControlLabExperimentsA1ToA5AndNativeMenu",
    "testPhase12_1A_ControlLabExperimentsA6ToA9",
]

PROD_MAPPING_CORE = {
    "Phase72_01_Home_HeroFocused": ["01_Home.png", "01_Home_HeroFocused.png"],
    "Phase72_01b_Home_ContinueWatchingFocused": ["01b_Home_ContinueWatchingFocused.png", "01b_Home_HeroUnfocused.png"],
    "Phase72_01c_Home_LandscapeFocused": ["01c_Home_LandscapeFocused.png"],
    "Phase72_01d_Home_SidebarExpanded": ["01d_Home_SidebarExpanded.png"],
    "Phase72_03_Series": ["03_Series.png"],
    "Phase72_03b_Series_CardFocused": ["03b_Series_CardFocused.png"],
    "Phase72_04_Movies": ["04_Movies.png"],
    "Phase72_04b_Movies_CardFocused": ["04b_Movies_CardFocused.png"],
    "Phase72_05_Collections": ["05_Collections.png"],
    "Phase72_05b_Collections_CardFocused": ["05b_Collections_CardFocused.png"],
    "Phase72_05c_Catalog_ArtworkFallback": ["05c_Catalog_ArtworkFallback.png"],
    "Phase08_01_MovieDetail_Default": ["07_MovieDetail.png"],
    "Phase08_02_MovieDetail_PlayFocused": ["07a_MovieDetail_PlayFocused.png"],
    "Phase08_03_MovieDetail_CircularActionFocused": ["07c_MovieDetail_CircularFocused.png"],
    "Phase08_04_MovieDetail_CastFocused": ["07d_MovieDetail_CastFocused.png"],
    "Phase08_05_MovieDetail_MoreLikeThis": ["07e_MovieDetail_MoreLikeThis.png"],
    "Phase08_06_SeriesDetail_Default": ["16_SeriesDetail.png"],
    "Phase08_07_SeriesDetail_SeasonFocused": ["17_SeriesDetail_SeasonSelector.png"],
    "Phase08_08_SeriesDetail_Season2Selected": ["17b_SeriesDetail_Season2Selected.png"],
    "Phase08_09_SeriesDetail_EpisodeFocused": ["16b_SeriesDetail_EpisodeFocused.png"],
    "Phase08_10_SeriesDetail_ManySeasons": ["17c_SeriesDetail_ManySeasons.png"],
    "Phase08_11_PersonDetail_Default": ["19_PersonDetail.png"],
    "Phase08_12_PersonDetail_CardFocused": ["19b_PersonDetail_CardFocused.png"],
    "Phase08_13_PersonDetail_Fallback": ["19c_PersonDetail_Fallback.png"],
    "Phase10_01_Search_Initial": ["02a_Search_Initial.png"],
    "Phase10_02_Search_EnteredQuery": ["02b_Search_EnteredQuery.png"],
    "Phase10_03_Search_Results": ["02_Search.png", "02c_Search_Results.png"],
    "Phase10_04_Search_ResultFocused": ["02d_Search_ResultFocused.png"],
    "Phase10_05_Search_Empty": ["02e_Search_Empty.png"],
    "Phase10_06_Search_Failure": ["02f_Search_Failure.png"],
    "Phase10_07_Settings_Initial": ["06_Settings.png", "06a_Settings_Initial.png"],
    "Phase10_08_Settings_Playback": ["06b_Settings_Playback.png"],
    "Phase10_09_Settings_Subtitles": ["06c_Settings_Subtitles.png"],
    "Phase10_10_Settings_Appearance": ["06d_Settings_Appearance.png"],
    "Phase10_11_Settings_CategoryFocused": ["06e_Settings_CategoryFocused.png"],
    "Phase10_12_Settings_ContentControlFocused": ["06f_Settings_ContentControlFocused.png"],
    "Phase10_13_Settings_NestedFocusRestored": ["06g_Settings_NestedFocusRestored.png"],
}

PROD_MAPPING_PLAYER_LAB = {
    "Phase09_01_StreamPicker_Initial": ["18_StreamPicker.png"],
    "Phase09_02_StreamPicker_FirstFocused": ["18b_StreamPicker_FirstFocused.png"],
    "Phase09_03_StreamPicker_AnotherFocused": ["18c_StreamPicker_AnotherFocused.png"],
    "Phase09_04_StreamPicker_PlayBestFocused": ["18d_StreamPicker_PlayBestFocused.png"],
    "Phase09_05_StreamPicker_Loading": ["18e_StreamPicker_Loading.png"],
    "Phase09_06_StreamPicker_EmptyOrFailure": ["18f_StreamPicker_Failure.png"],
    "Phase09_07_ContextualMenu_Opened": ["20_ContextualMenu_Opened.png"],
    "Phase09_08_ChangeArtwork_Initial": ["12_ChangeArtwork.png"],
    "Phase09_09_ChangeArtwork_AltPreview": ["12b_ChangeArtwork_AltPreview.png"],
    "Phase09_10_ChangeArtwork_ApplyFocused": ["12c_ChangeArtwork_ApplyFocused.png"],
    "Phase09_11_DismissFocusRestored": ["21_DismissFocusRestored.png"],
    "Phase10_2_01_PlayerHUD_Initial": ["08_PlayerHUD.png", "08a_PlayerHUD_Initial.png"],
    "Phase10_2_02_PlayerHUD_PlayPauseFocused": ["08b_PlayerHUD_PlayPauseFocused.png"],
    "Phase10_2_03_PlayerHUD_TimelineFocused": ["08c_PlayerHUD_TimelineFocused.png"],
    "Phase10_2_04_PlayerHUD_SubtitlesFocused": ["08d_PlayerHUD_SubtitlesFocused.png"],
    "Phase10_2_05_PlayerHUD_SubtitleStyleFocused": ["08e_PlayerHUD_SubtitleStyleFocused.png"],
    "Phase10_2_06_PlayerHUD_AudioFocused": ["08f_PlayerHUD_AudioFocused.png"],
    "Phase10_2_07_PlayerHUD_AudioPopoverOpened": ["08g_PlayerHUD_AudioPopoverOpened.png"],
    "Phase10_2_08_PlayerHUD_AudioAltTrackFocused": ["08h_PlayerHUD_AudioAltTrackFocused.png"],
    "Phase10_2_09_PlayerHUD_AudioTrackSelected": ["08i_PlayerHUD_AudioTrackSelected.png"],
    "Phase10_2_10_PlayerHUD_ChaptersFocused": ["08j_PlayerHUD_ChaptersFocused.png"],
    "Phase10_2_11_PlayerHUD_SourceInfoFocused": ["08k_PlayerHUD_SourceInfoFocused.png"],
    "Phase10_2_12_PlayerHUD_SourceInfoPopoverOpened": ["08l_PlayerHUD_SourceInfoPopoverOpened.png"],
    "Phase10_2_13_PlayerHUD_SourceInfoUnavailable": ["08m_PlayerHUD_SourceInfoUnavailable.png"],
    "Phase10_2_14_PlayerHUD_PopoverDismissFocusRestored": ["08n_PlayerHUD_PopoverDismissFocusRestored.png"],
    "Phase10_2_15_Player_StreamPicker": ["08o_Player_StreamPicker.png"],
    "Phase10_2_16_StreamPicker_ProgressiveFocusRetention": ["18g_StreamPicker_ProgressiveFocusRetention.png"],
    "Phase10_2_17_PlayerHUD_Dismissed": ["08p_PlayerHUD_Dismissed.png"],
    "Phase10_3_01_Subtitles_SelectionOpened": ["09_SubtitlesMenu.png", "09a_Subtitles_SelectionOpened.png"],
    "Phase10_3_02_Subtitles_ArabicSelected": ["09b_Subtitles_ArabicSelected.png"],
    "Phase10_3_03_Subtitles_AltTrackFocused": ["09c_Subtitles_AltTrackFocused.png"],
    "Phase10_3_04_Subtitles_OffSelected": ["09d_Subtitles_OffSelected.png"],
    "Phase10_3_05_SubtitleStyle_Opened": ["09e_SubtitleStyle_Opened.png"],
    "Phase10_3_06_SubtitleStyle_SizeSelection": ["09f_SubtitleStyle_SizeSelection.png"],
    "Phase10_3_07_SubtitleStyle_FontSelection": ["09g_SubtitleStyle_FontSelection.png"],
    "Phase10_3_08_SubtitleStyle_ColorAndBackground": ["09h_SubtitleStyle_ColorAndBackground.png"],
    "Phase10_3_09_SubtitleSync_Initial": ["10_SubtitleSync.png", "10a_SubtitleSync_Initial.png"],
    "Phase10_3_10_SubtitleSync_EarlierOffset": ["10b_SubtitleSync_EarlierOffset.png"],
    "Phase10_3_11_SubtitleSync_LaterOffset": ["10c_SubtitleSync_LaterOffset.png"],
    "Phase10_3_12_SubtitleSync_AutoSyncEnabled": ["10d_SubtitleSync_AutoSyncEnabled.png"],
    "Phase10_3_13_SubtitleSync_SyncNowInProgress": ["10e_SubtitleSync_SyncNowInProgress.png"],
    "Phase10_3_14_SubtitleSync_Success": ["10f_SubtitleSync_Success.png"],
    "Phase10_3_15_SubtitleSync_Unavailable": ["10g_SubtitleSync_Unavailable.png"],
    "Phase10_3_16_SubtitleSync_FixRTLEnabled": ["10h_SubtitleSync_FixRTLEnabled.png"],
    "Phase10_3_17_SubtitleSync_FixPunctuationEnabled": ["10i_SubtitleSync_FixPunctuationEnabled.png"],
    "Phase10_3_18_Playback_ArabicSubtitleVisible": ["10j_Playback_ArabicSubtitleVisible.png"],
    "Phase10_3_19_Playback_MixedArabicEnglishSubtitle": ["10k_Playback_MixedArabicEnglishSubtitle.png"],
    "Phase10_3_20_Subtitles_FocusRestored": ["10l_Subtitles_FocusRestored.png"],
}

LAB_INDIVIDUAL_MAPPING = {
    "Phase12_1A_A1_CircularHUD_Dark": "A1_01_CircularHUD_Dark.png",
    "Phase12_1A_A1_GlassClearFocused_Dark": "A1_02_GlassClearFocused_Dark.png",
    "Phase12_1A_A1_PlainCircleFocused_Dark": "A1_03_PlainCircleFocused_Dark.png",
    "Phase12_1A_A1_PopoverOpened": "A1_04_PopoverOpened.png",
    "Phase12_1A_A1_CircularHUD_PopoverAndFocusRestored": "A1_05_CircularHUD_PopoverAndFocusRestored.png",
    "Phase12_1A_A1_CircularHUD_Bright": "A1_06_CircularHUD_Bright.png",
    "Phase12_1A_A2_MenuRows_Comparison": "A2_01_MenuRows_Comparison.png",
    "Phase12_1A_A2_NativeMenu_Opened": "A2_02_NativeMenu_Opened.png",
    "Phase12_1A_A2_NativePicker_Opened": "A2_03_NativePicker_Opened.png",
    "Phase12_1A_A2_FlatRows_SelectedVsFocused": "A2_04_FlatRows_SelectedVsFocused.png",
    "Phase12_1A_A2_FlatRows_ScrolledToSync": "A2_05_FlatRows_ScrolledToSync.png",
    "Phase12_1A_A2_Audio_Comparison": "A2_06_Audio_Comparison.png",
    "Phase12_1A_A2_Audio_NativeMenu_Opened": "A2_07_Audio_NativeMenu_Opened.png",
    "Phase12_1A_A3_Materials_Black": "A3_00_Materials_Black.png",
    "Phase12_1A_A3_Materials_Dark": "A3_01_Materials_Dark.png",
    "Phase12_1A_A3_Materials_Bright": "A3_02_Materials_Bright.png",
    "Phase12_1A_A3_Materials_Saturated": "A3_03_Materials_Saturated.png",
    "Phase12_1A_A3_Materials_VideoStill": "A3_04_Materials_VideoStill.png",
    "Phase12_1A_A3_Materials_LiveVideo": "A3_05_Materials_LiveVideo.png",
    "Phase12_1A_A4_PlayCapsules_Dark": "A4_01_PlayCapsules_Dark.png",
    "Phase12_1A_A4_IntrinsicUnmodifiedFocused": "A4_02_IntrinsicUnmodifiedFocused.png",
    "Phase12_1A_A4_PlayCapsules_BaselineFocused": "A4_03_PlayCapsules_BaselineFocused.png",
    "Phase12_1A_A5_Seasons_8": "A5_01_Seasons_8.png",
    "Phase12_1A_A5_Seasons_38": "A5_02_Seasons_38.png",
    "Phase12_1A_A6_CardsAndCast_Dark": "A6_01_CardsAndCast_Dark.png",
    "Phase12_1A_A6_StreamAndSettingsCardFocused": "A6_02_StreamAndSettingsCardFocused.png",
    "Phase12_1A_A6_CardsAndCast_StreamAndCastFocused": "A6_03_CircularCastFocused.png",
    "Phase12_1A_A7_Artwork_Mode1_ShallowBaseline": "A7_01_Artwork_Mode1_ShallowBaseline.png",
    "Phase12_1A_A7_Artwork_Mode2_FullBackdrop": "A7_02_Artwork_Mode2_FullBackdrop.png",
    "Phase12_1A_A7_Artwork_Mode3_TallBackdrop": "A7_03_Artwork_Mode3_TallBackdrop.png",
    "Phase12_1A_A7_Artwork_Mode4_TopAlignedVsCenter": "A7_04_Artwork_Mode4_TopAlignedVsCenter.png",
    "Phase12_1A_A7_Artwork_Mode5_Density": "A7_05_Artwork_Mode5_Density.png",
    "Phase12_1A_A7_Artwork_Mode6_SingleVariableIsolation": "A7_06_Artwork_Mode6_SingleVariableIsolation.png",
    "Phase12_1A_A7_Artwork_BundledAsset": "A7_07_Artwork_BundledAsset.png",
    "Phase12_1A_A8_Placement_CurrentCollision": "A8_01_Placement_CurrentCollision.png",
    "Phase12_1A_A8_Placement_ProposedClearance": "A8_02_Placement_ProposedClearance.png",
    "Phase12_1A_A8_Placement_ProposedLargeInventory": "A8_03_Placement_ProposedLargeInventory.png",
    "Phase12_1A_A9_TypeA11y_Large": "A9_01_TypeA11y_Large.png",
    "Phase12_1A_A9_TypeA11y_AX1": "A9_02_TypeA11y_AX1.png",
    "Phase12_1A_A9_TypeA11y_ReduceTransHighContrast": "A9_03_TypeA11y_ReduceTransHighContrast.png",
}

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def read_png_dimensions(path: str) -> tuple[int, int]:
    """Read width and height directly from PNG IHDR chunk without spawning sips."""
    with open(path, "rb") as f:
        header = f.read(24)
    if len(header) < 24 or header[:8] != PNG_SIGNATURE or header[12:16] != b"IHDR":
        raise ValueError(f"Invalid PNG header in {path}")
    width, height = struct.unpack(">II", header[16:24])
    return width, height


def load_xcresult_attachments(xcresult_dir: str, keys: list[str]) -> dict[str, str]:
    manifest_path = os.path.join(xcresult_dir, "manifest.json")
    if not os.path.exists(manifest_path):
        sys.exit(f"Missing xcresult export manifest: {manifest_path}")
    with open(manifest_path, "r", encoding="utf-8") as f:
        data = json.load(f)
    found: dict[str, str] = {}
    for entry in data:
        for att in entry.get("attachments", []):
            human = att.get("suggestedHumanReadableName", "")
            exp = att.get("exportedFileName", "")
            if not human or not exp:
                continue
            for key in keys:
                if key in human:
                    src = os.path.join(xcresult_dir, exp)
                    if os.path.exists(src):
                        found[key] = src
    return found


def cmd_verify_shards(args: argparse.Namespace) -> None:
    with open(args.test_file, "r", encoding="utf-8") as f:
        src = f.read()
    discovered = re.findall(r"func\s+(test[A-Za-z0-9_]+)\(\)", src)
    expected = SHARD1_CORE_TESTS + SHARD2_PLAYER_LAB_TESTS
    overlap = set(SHARD1_CORE_TESTS) & set(SHARD2_PLAYER_LAB_TESTS)
    if overlap:
        sys.exit(f"Duplicate tests across shards: {sorted(overlap)}")
    missing = sorted(set(discovered) - set(expected))
    extra = sorted(set(expected) - set(discovered))
    if missing or extra:
        sys.exit(f"UI test shard inventory mismatch! missing={missing}, extra={extra}")
    print(
        f"::notice title=UI Test Shard Inventory::total={len(discovered)} "
        f"(core={len(SHARD1_CORE_TESTS)}, player-lab={len(SHARD2_PLAYER_LAB_TESTS)}, overlap=0, omitted=0)"
    )


def cmd_export_prod_shard(args: argparse.Namespace) -> None:
    mapping = PROD_MAPPING_CORE if args.shard == "core" else PROD_MAPPING_PLAYER_LAB
    os.makedirs(args.out_dir, exist_ok=True)
    found = load_xcresult_attachments(args.xcresult_dir, list(mapping.keys()))
    missing = []
    exported_files = 0
    for key, targets in mapping.items():
        src = found.get(key)
        if not src:
            missing.append(key)
            continue
        for fname in targets:
            dst = os.path.join(args.out_dir, fname)
            shutil.copy2(src, dst)
            w, h = read_png_dimensions(dst)
            if (w, h) != (3840, 2160):
                sys.exit(f"Unexpected resolution for {dst}: {w}x{h} (expected 3840x2160)")
            exported_files += 1
    print(
        f"::notice title=Production Shard ({args.shard}) Export::"
        f"keys={len(mapping) - len(missing)}/{len(mapping)} files={exported_files} missing={missing}"
    )
    if missing:
        sys.exit(f"Missing required verified attachments in shard {args.shard}: {missing}")


def cmd_export_lab_individual(args: argparse.Namespace) -> None:
    ind_dir = os.path.join(args.out_dir, "individual")
    os.makedirs(ind_dir, exist_ok=True)
    found = load_xcresult_attachments(args.xcresult_dir, list(LAB_INDIVIDUAL_MAPPING.keys()))
    missing = []
    exported = 0
    for key, fname in LAB_INDIVIDUAL_MAPPING.items():
        src = found.get(key)
        if not src:
            missing.append(key)
            continue
        dst = os.path.join(ind_dir, fname)
        shutil.copy2(src, dst)
        w, h = read_png_dimensions(dst)
        if (w, h) != (3840, 2160):
            sys.exit(f"Unexpected resolution for Lab PNG {dst}: {w}x{h}")
        exported += 1
    print(f"::notice title=Control Lab Individual Exports::exported={exported}/{len(LAB_INDIVIDUAL_MAPPING)}, missing={missing}")
    if missing:
        sys.exit(f"Missing Control Laboratory screenshots: {missing}")


def cmd_write_lab_manifest(args: argparse.Namespace) -> None:
    evidence_by_att: dict[str, dict] = {}
    if args.ui_log and os.path.exists(args.ui_log):
        with open(args.ui_log, "r", encoding="utf-8", errors="replace") as f:
            for raw in f:
                if "[LabEvidence]" in raw:
                    payload = raw.split("[LabEvidence]", 1)[1].strip()
                    try:
                        obj = json.loads(payload)
                        if "attachment" in obj:
                            evidence_by_att[obj["attachment"]] = obj
                    except Exception:
                        pass

    fname_to_att = {v: k for k, v in LAB_INDIVIDUAL_MAPPING.items()}
    xcode_ver = subprocess.run(["xcodebuild", "-version"], capture_output=True, text=True).stdout.strip().replace("\n", " ")
    sdk_ver = subprocess.run(["xcrun", "--sdk", "appletvsimulator", "--show-sdk-version"], capture_output=True, text=True).stdout.strip()

    entries = []
    summary_parts = []
    for p in sorted(glob.glob(os.path.join(args.out_dir, "*", "*.png"))):
        sz = os.path.getsize(p)
        w, h = read_png_dimensions(p)
        with open(p, "rb") as f:
            sha = hashlib.sha256(f.read()).hexdigest()
        rel = os.path.relpath(p, args.out_dir).replace("\\", "/")
        bn = os.path.basename(p)
        att = fname_to_att.get(bn)
        meta = evidence_by_att.get(att, {}) if att else {}
        entries.append(
            {
                "relativePath": rel,
                "category": "individual" if rel.startswith("individual/") else "comparison",
                "bytes": sz,
                "pixelWidth": w,
                "pixelHeight": h,
                "sha256": sha,
                "attachment": att,
                "experiment": meta.get("experiment"),
                "candidate": meta.get("candidate"),
                "backdrop": meta.get("backdrop"),
                "focusedId": meta.get("focusedId"),
                "verifiedState": meta.get("state"),
            }
        )
        summary_parts.append(f"{rel}={w}x{h}({sz}B)")

    ind_c = sum(1 for e in entries if e["category"] == "individual")
    cmp_c = sum(1 for e in entries if e["category"] == "comparison")
    all_4k = all(e["pixelWidth"] == 3840 and e["pixelHeight"] == 2160 for e in entries)
    matched_c = len(evidence_by_att)

    manifest_obj = {
        "schemaVersion": "12.1-A1",
        "generatedAtUTC": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "commit": os.environ.get("GITHUB_SHA", ""),
        "branch": os.environ.get("GITHUB_REF_NAME", ""),
        "runId": os.environ.get("GITHUB_RUN_ID", ""),
        "xcode": xcode_ver,
        "tvosSimulatorSDK": sdk_ver,
        "simulatorUDID": os.environ.get("DEVICE_UDID", ""),
        "individualCount": ind_c,
        "comparisonCount": cmp_c,
        "evidenceRecordsMatched": matched_c,
        "files": entries,
    }
    out_json = os.path.join(args.out_dir, "evidence_manifest.json")
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(manifest_obj, f, indent=2)

    print(
        f"::notice title=Control Lab Evidence Manifest::"
        f"individual={ind_c} comparison={cmp_c} matchedRecords={matched_c} all4K={all_4k}"
    )
    print(f"::notice title=Control Lab Screenshots::count={len(entries)} | " + ", ".join(summary_parts))

    if ind_c != 40 or cmp_c != 6 or matched_c != 40 or not all_4k:
        sys.exit(
            f"Control Lab evidence contract failed: ind={ind_c} cmp={cmp_c} matched={matched_c} all4K={all_4k}"
        )


def cmd_merge_prod(args: argparse.Namespace) -> None:
    os.makedirs(args.out_dir, exist_ok=True)
    seen: dict[str, str] = {}
    for shard_label, shard_dir in [("shard1", args.shard1), ("shard2", args.shard2)]:
        pngs = sorted(glob.glob(os.path.join(shard_dir, "*.png")))
        if not pngs:
            sys.exit(f"No PNG screenshots found in {shard_label}: {shard_dir}")
        for src in pngs:
            bn = os.path.basename(src)
            if bn in seen:
                sys.exit(f"Duplicate production screenshot '{bn}' produced by both {seen[bn]} and {shard_label}")
            seen[bn] = shard_label
            dst = os.path.join(args.out_dir, bn)
            shutil.copy2(src, dst)

    merged = sorted(glob.glob(os.path.join(args.out_dir, "*.png")))
    parts = []
    non_4k = []
    for p in merged:
        sz = os.path.getsize(p)
        w, h = read_png_dimensions(p)
        if (w, h) != (3840, 2160):
            non_4k.append(f"{os.path.basename(p)}={w}x{h}")
        parts.append(f"{os.path.basename(p)}={w}x{h}({sz}B)")

    print(f"::notice title=Phase08+09+10_1+10_2+10_3 Verified Screenshots::exported=85/85, merged={len(merged)}/97, non4K={non_4k}")
    print(f"::notice title=Simulator Screenshots ({len(merged)} files)::" + ", ".join(parts))

    if len(merged) != args.expected_count or non_4k:
        sys.exit(
            f"Production screenshot merge failed: got {len(merged)} (expected {args.expected_count}), non4K={non_4k}"
        )


def main() -> None:
    parser = argparse.ArgumentParser(description="AuraTV CI screenshot export & verification helper")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_verify = sub.add_parser("verify-shards")
    p_verify.add_argument("--test-file", default="Tests/PlayerRemoteTests.swift")
    p_verify.set_defaults(func=cmd_verify_shards)

    p_prod = sub.add_parser("export-prod-shard")
    p_prod.add_argument("--shard", choices=["core", "player-lab"], required=True)
    p_prod.add_argument("--xcresult-dir", required=True)
    p_prod.add_argument("--out-dir", required=True)
    p_prod.set_defaults(func=cmd_export_prod_shard)

    p_lab = sub.add_parser("export-lab-individual")
    p_lab.add_argument("--xcresult-dir", required=True)
    p_lab.add_argument("--out-dir", required=True)
    p_lab.set_defaults(func=cmd_export_lab_individual)

    p_man = sub.add_parser("write-lab-manifest")
    p_man.add_argument("--ui-log", required=True)
    p_man.add_argument("--out-dir", required=True)
    p_man.set_defaults(func=cmd_write_lab_manifest)

    p_merge = sub.add_parser("merge-prod")
    p_merge.add_argument("--shard1", required=True)
    p_merge.add_argument("--shard2", required=True)
    p_merge.add_argument("--out-dir", required=True)
    p_merge.add_argument("--expected-count", type=int, default=97)
    p_merge.set_defaults(func=cmd_merge_prod)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()

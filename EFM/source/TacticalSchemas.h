// GPL-3.0-or-later. Fixed parameter schemas; indices match names within each block.
#pragma once
#include <array>
namespace Tactical {
struct Ingress {
    enum Field : unsigned {
        SCHEMA,
        SEQUENCE,
        TIME,
        GENERATION,
        POWER,
        POSE_VALID,
        POSITION_VALID,
        N,
        U,
        E,
        HEADING,
        PITCH,
        ROLL,
        RF_COUNT,
        NAV,
        PASSIVE,
        CRITICAL,
        count
    };
    static constexpr std::array<const char *, count> names{
        "SCHEMA", "SEQUENCE", "TIME",  "GENERATION", "POWER",    "POSE_VALID", "POSITION_VALID", "N",       "U",
        "E",      "HEADING",  "PITCH", "ROLL",       "RF_COUNT", "NAV",        "PASSIVE",        "CRITICAL"};
};
struct RFInput {
    enum Field : unsigned {
        SOURCE,
        AGE,
        AZ,
        EL,
        SIGNAL,
        POWER_VALID,
        POWER,
        LABEL,
        GENERAL,
        FRIENDLY,
        HOSTILE,
        IDENTITY_KNOWN,
        IDENTITY_TIME,
        HOSTILE_KNOWN,
        HOSTILE_TIME,
        WORLD_VALID,
        WN,
        WU,
        WE,
        ORIGIN_VALID,
        ON,
        OU,
        OE,
        OT,
        GEO_VALID,
        GEO_N,
        GEO_U,
        GEO_E,
        GEO_TIME,
        GEO_RADIUS,
        GEO_SAMPLES,
        GEO_EXPIRY,
        GEO_GROWTH,
        GEO_STATUS,
        count
    };
    static constexpr std::array<const char *, count> names{"SOURCE",
                                                           "AGE",
                                                           "AZ",
                                                           "EL",
                                                           "SIGNAL",
                                                           "POWER_VALID",
                                                           "POWER",
                                                           "LABEL",
                                                           "GENERAL",
                                                           "FRIENDLY",
                                                           "HOSTILE",
                                                           "IDENTITY_KNOWN",
                                                           "IDENTITY_TIME",
                                                           "HOSTILE_KNOWN",
                                                           "HOSTILE_TIME",
                                                           "WORLD_VALID",
                                                           "WN",
                                                           "WU",
                                                           "WE",
                                                           "ORIGIN_VALID",
                                                           "ON",
                                                           "OU",
                                                           "OE",
                                                           "OT",
                                                           "GEO_VALID",
                                                           "GEO_N",
                                                           "GEO_U",
                                                           "GEO_E",
                                                           "GEO_TIME",
                                                           "GEO_RADIUS",
                                                           "GEO_SAMPLES",
                                                           "GEO_EXPIRY",
                                                           "GEO_GROWTH",
                                                           "GEO_STATUS"};
};
struct RadarHeader {
    enum Field : unsigned { SCHEMA, SEQUENCE, SOURCE_EPOCH, TIME, count };
    static constexpr std::array<const char *, count> names{"SCHEMA", "SEQUENCE", "SOURCE_EPOCH", "TIME"};
};
struct RadarInput {
    enum Field : unsigned {
        VALID,
        SOURCE,
        AGE,
        AZ,
        EL,
        RANGE,
        MEASURED_RANGE,
        QUALITY,
        POSITION_VALID,
        N,
        U,
        E,
        VN,
        VU,
        VE,
        MEASUREMENT_SOURCE,
        VELOCITY_VALID,
        ASSOCIATION_VALID,
        POSITION_SIGMA_M,
        VELOCITY_SIGMA_MPS,
        SELECTED,
        IDENTITY_KNOWN,
        IDENTITY_TIME,
        FRIENDLY,
        HOSTILE,
        COALITION_KNOWN,
        COALITION_AFFILIATION,
        TYPE_NAME,
        count
    };
    static constexpr std::array<const char *, count> names{"VALID",
                                                           "SOURCE",
                                                           "AGE",
                                                           "AZ",
                                                           "EL",
                                                           "RANGE",
                                                           "MEASURED_RANGE",
                                                           "QUALITY",
                                                           "POSITION_VALID",
                                                           "N",
                                                           "U",
                                                           "E",
                                                           "VN",
                                                           "VU",
                                                           "VE",
                                                           "MEASUREMENT_SOURCE",
                                                           "VELOCITY_VALID",
                                                           "ASSOCIATION_VALID",
                                                           "POSITION_SIGMA_M",
                                                           "VELOCITY_SIGMA_MPS",
                                                           "SELECTED",
                                                           "IDENTITY_KNOWN",
                                                           "IDENTITY_TIME",
                                                           "FRIENDLY",
                                                           "HOSTILE",
                                                           "COALITION_KNOWN",
                                                           "COALITION_AFFILIATION",
                                                           "TYPE_NAME"};
};
struct DatalinkHeader {
    enum Field : unsigned { SCHEMA, SEQUENCE, EPOCH, TIME, COUNT, OWN, count };
    static constexpr std::array<const char *, count> names{"SCHEMA", "SEQUENCE", "EPOCH", "TIME", "COUNT", "OWN"};
};
struct DatalinkInput {
    enum Field : unsigned {
        SOURCE,
        REPORTER,
        LINK,
        TIME,
        N,
        U,
        E,
        VN,
        VU,
        VE,
        AFFILIATION,
        FLIGHT,
        PPLI,
        OBSERVATION_KNOWN,
        OBSERVATION_TIME,
        RECEIVE_TIME,
        DISPLAY_SCHEMA,
        DISPLAY_AFFILIATION,
        DISPLAY_FLIGHT,
        TYPE_NAME,
        count
    };
    static constexpr std::array<const char *, count> names{"SOURCE",
                                                           "REPORTER",
                                                           "LINK",
                                                           "TIME",
                                                           "N",
                                                           "U",
                                                           "E",
                                                           "VN",
                                                           "VU",
                                                           "VE",
                                                           "AFFILIATION",
                                                           "FLIGHT",
                                                           "PPLI",
                                                           "OBSERVATION_KNOWN",
                                                           "OBSERVATION_TIME",
                                                           "RECEIVE_TIME",
                                                           "DISPLAY_SCHEMA",
                                                           "DISPLAY_AFFILIATION",
                                                           "DISPLAY_FLIGHT",
                                                           "TYPE_NAME"};
};
struct MWSHeader {
    enum Field : unsigned { PUBLISH_SEQUENCE, PUBLISH_SCHEMA, EPOCH, PUBLISH_TIME, count };
    static constexpr std::array<const char *, count> names{"PUBLISH_SEQUENCE", "PUBLISH_SCHEMA", "EPOCH",
                                                           "PUBLISH_TIME"};
};
struct MWSInput {
    enum Field : unsigned { VALID, SOURCE, AGE, AZ, EL, count };
    static constexpr std::array<const char *, count> names{"VALID", "SOURCE", "AGE", "AZ", "EL"};
};
struct IRSTHeader {
    enum Field : unsigned { SEQ, TIME, EPOCH, READY, REASON, SCAN_AZ, SCAN_EL, Overflow, AVAILABLE, SELECTED, count };
    static constexpr std::array<const char *, count> names{"SEQ",     "TIME",    "EPOCH",    "READY",     "REASON",
                                                           "SCAN_AZ", "SCAN_EL", "OVERFLOW", "AVAILABLE", "SELECTED"};
};
struct IRSTInput {
    enum Field : unsigned { VALID, ID, TIME, AZ, EL, count };
    static constexpr std::array<const char *, count> names{"VALID", "ID", "TIME", "AZ", "EL"};
};
struct PictureHeader {
    enum Field : unsigned { SCHEMA, SEQUENCE, EPOCH, TIME, COUNT, Overflow, count };
    static constexpr std::array<const char *, count> names{"SCHEMA", "SEQUENCE", "EPOCH", "TIME", "COUNT", "OVERFLOW"};
};
struct PictureOutput {
    enum Field : unsigned {
        SOURCE,
        SOURCES,
        AGE,
        AZ,
        EL,
        AFFILIATION,
        DISPLAY_SCHEMA,
        DISPLAY_AFFILIATION,
        LABEL_CODE,
        IDENTITY_CONFLICT,
        FRIENDLY_PROTECTED,
        RANGE_VALID,
        RANGE_M,
        RANGE_ESTIMATED,
        MEASURED_RANGE_M,
        RANGE_TIME,
        RADAR_AGE,
        UNCERTAINTY_VALID,
        UNCERTAINTY_RAD,
        SELECTED,
        RADAR_SOURCE,
        RADAR_EPOCH,
        IRST_AGE,
        RADAR_MEASUREMENT_SOURCE,
        WEAPON_AUTHORITY,
        DATALINK,
        DATALINK_AGE,
        DATALINK_REPORTER,
        DATALINK_COAST,
        DATALINK_OBSERVATION_KNOWN,
        DATALINK_RECEIVE_AGE,
        RF_SIGNAL,
        RF_GENERAL,
        RF_POWER_VALID,
        RF_POWER,
        RF_DIRECTION_VALID,
        RF_WORLD_N,
        RF_WORLD_U,
        RF_WORLD_E,
        GEO_VALID,
        GEO_N,
        GEO_U,
        GEO_E,
        GEO_RADIUS_M,
        GEO_AGE,
        GEO_SAMPLES,
        OPTICAL,
        RF_AGE,
        RF_COAST,
        OPTICAL_AGE,
        OPTICAL_COAST,
        THREAT_PRIORITY,
        DIRECTION_SOURCE,
        VALID,
        count
    };
    static constexpr std::array<const char *, count> names{"SOURCE",
                                                           "SOURCES",
                                                           "AGE",
                                                           "AZ",
                                                           "EL",
                                                           "AFFILIATION",
                                                           "DISPLAY_SCHEMA",
                                                           "DISPLAY_AFFILIATION",
                                                           "LABEL_CODE",
                                                           "IDENTITY_CONFLICT",
                                                           "FRIENDLY_PROTECTED",
                                                           "RANGE_VALID",
                                                           "RANGE_M",
                                                           "RANGE_ESTIMATED",
                                                           "MEASURED_RANGE_M",
                                                           "RANGE_TIME",
                                                           "RADAR_AGE",
                                                           "UNCERTAINTY_VALID",
                                                           "UNCERTAINTY_RAD",
                                                           "SELECTED",
                                                           "RADAR_SOURCE",
                                                           "RADAR_EPOCH",
                                                           "IRST_AGE",
                                                           "RADAR_MEASUREMENT_SOURCE",
                                                           "WEAPON_AUTHORITY",
                                                           "DATALINK",
                                                           "DATALINK_AGE",
                                                           "DATALINK_REPORTER",
                                                           "DATALINK_COAST",
                                                           "DATALINK_OBSERVATION_KNOWN",
                                                           "DATALINK_RECEIVE_AGE",
                                                           "RF_SIGNAL",
                                                           "RF_GENERAL",
                                                           "RF_POWER_VALID",
                                                           "RF_POWER",
                                                           "RF_DIRECTION_VALID",
                                                           "RF_WORLD_N",
                                                           "RF_WORLD_U",
                                                           "RF_WORLD_E",
                                                           "GEO_VALID",
                                                           "GEO_N",
                                                           "GEO_U",
                                                           "GEO_E",
                                                           "GEO_RADIUS_M",
                                                           "GEO_AGE",
                                                           "GEO_SAMPLES",
                                                           "OPTICAL",
                                                           "RF_AGE",
                                                           "RF_COAST",
                                                           "OPTICAL_AGE",
                                                           "OPTICAL_COAST",
                                                           "THREAT_PRIORITY",
                                                           "DIRECTION_SOURCE",
                                                           "VALID"};
};
struct Controls {
    enum Field : unsigned {
        F22_RADAR_RANGE_NM,
        F22_AG_RADAR_PAGE,
        F22_NAV_STEER_STAMP,
        F22_NAV_SOURCE,
        F22_NAV_VALID,
        F22_NAV_OWN_VALID,
        F22_NAV_STEER_VALID,
        F22_RADAR_PAN_X,
        F22_RADAR_PAN_Y,
        F22_NAV_OWN_N,
        F22_NAV_OWN_E,
        F22_NAV_TARGET_N,
        F22_NAV_TARGET_E,
        HUD_WP_INDEX,
        F22_RADAR_ZOOM,
        F22_DEF_DISPLAY_RANGE_NM,
        count
    };
    static constexpr std::array<const char *, count> names{
        "F22_RADAR_RANGE_NM", "F22_AG_RADAR_PAGE", "F22_NAV_STEER_STAMP", "F22_NAV_SOURCE",
        "F22_NAV_VALID",      "F22_NAV_OWN_VALID", "F22_NAV_STEER_VALID", "F22_RADAR_PAN_X",
        "F22_RADAR_PAN_Y",    "F22_NAV_OWN_N",     "F22_NAV_OWN_E",       "F22_NAV_TARGET_N",
        "F22_NAV_TARGET_E",   "HUD_WP_INDEX",      "F22_RADAR_ZOOM",      "F22_DEF_DISPLAY_RANGE_NM"};
};
struct RouteInput {
    enum Field : unsigned { VALID, ACTIVE, N1, E1, N2, E2, count };
    static constexpr std::array<const char *, count> names{"VALID", "ACTIVE", "N1", "E1", "N2", "E2"};
};
struct ScopeInput {
    enum Field : unsigned { VALID, SOURCE, count };
    static constexpr std::array<const char *, count> names{"VALID", "SOURCE"};
};
struct RouteOutput {
    enum Field : unsigned { X1, Y1, X2, Y2, ACTIVE, VALID, count };
    static constexpr std::array<const char *, count> names{"X1", "Y1", "X2", "Y2", "ACTIVE", "VALID"};
};
struct OffboardOutput {
    enum Field : unsigned {
        X,
        Y,
        SOURCE,
        AGE,
        LINK,
        REPORTER,
        AFFILIATION,
        ROT,
        COAST,
        VALID,
        OFFSCALE,
        RF_SIGNAL,
        IRST,
        MWS_CURRENT,
        IDENTITY_CONFLICT,
        SA_SELECTED,
        VECTOR_ROT,
        VECTOR_VALID,
        VECTOR_LEN,
        count
    };
    static constexpr std::array<const char *, count> names{
        "X",           "Y",           "SOURCE",       "AGE",         "LINK",
        "REPORTER",    "AFFILIATION", "ROT",          "COAST",       "VALID",
        "OFFSCALE",    "RF_SIGNAL",   "IRST",         "MWS_CURRENT", "IDENTITY_CONFLICT",
        "SA_SELECTED", "VECTOR_ROT",  "VECTOR_VALID", "VECTOR_LEN"};
};
struct GeoOutput {
    enum Field : unsigned {
        X,
        Y,
        SOURCE,
        AGE,
        AFFILIATION,
        H_X1,
        H_Y1,
        H_X2,
        H_Y2,
        H_VALID,
        V_X1,
        V_Y1,
        V_X2,
        V_Y2,
        V_VALID,
        VALID,
        count
    };
    static constexpr std::array<const char *, count> names{"X",    "Y",    "SOURCE",  "AGE",     "AFFILIATION", "H_X1",
                                                           "H_Y1", "H_X2", "H_Y2",    "H_VALID", "V_X1",        "V_Y1",
                                                           "V_X2", "V_Y2", "V_VALID", "VALID"};
};
struct BearingOutput {
    enum Field : unsigned {
        X,
        Y,
        AGE,
        SOURCE,
        OPTICAL,
        IRST,
        IRST_CONTRIBUTOR,
        COAST,
        AFFILIATION,
        COUNT,
        EXTRA_COUNT,
        VALID,
        count
    };
    static constexpr std::array<const char *, count> names{
        "X",     "Y",           "AGE",   "SOURCE",      "OPTICAL", "IRST", "IRST_CONTRIBUTOR",
        "COAST", "AFFILIATION", "COUNT", "EXTRA_COUNT", "VALID"};
};
struct DisplayOutput {
    enum Field : unsigned {
        NAV_X,
        NAV_Y,
        NAV_ID,
        NAV_VALID,
        NAV_LAYER,
        PASSIVE_LAYER,
        DL_COUNT,
        DL_OVERFLOW,
        GEO_COUNT,
        GEO_OVERFLOW,
        BEARING_TOTAL,
        BEARING_SHOWN,
        BEARING_OMITTED,
        SELECTED_RADAR,
        SELECTED_RF,
        SELECTED_OPTICAL,
        SELECTED_IRST,
        VALID,
        count
    };
    static constexpr std::array<const char *, count> names{
        "NAV_X",           "NAV_Y",          "NAV_ID",      "NAV_VALID",        "NAV_LAYER",     "PASSIVE_LAYER",
        "DL_COUNT",        "DL_OVERFLOW",    "GEO_COUNT",   "GEO_OVERFLOW",     "BEARING_TOTAL", "BEARING_SHOWN",
        "BEARING_OMITTED", "SELECTED_RADAR", "SELECTED_RF", "SELECTED_OPTICAL", "SELECTED_IRST", "VALID"};
};
struct DonorOutput {
    enum Field : unsigned {
        VALID,
        SOURCE,
        AWARENESS_ACCEPTED,
        STATUS,
        COUNT,
        REPORTER,
        LINK,
        OBSERVATION_KNOWN,
        OBSERVATION_AGE,
        RECEIVE_AGE,
        POSITION_STATE,
        IDENTITY_CONFLICT,
        WEAPON_AUTHORITY,
        count
    };
    static constexpr std::array<const char *, count> names{"VALID",
                                                           "SOURCE",
                                                           "AWARENESS_ACCEPTED",
                                                           "STATUS",
                                                           "COUNT",
                                                           "REPORTER",
                                                           "LINK",
                                                           "OBSERVATION_KNOWN",
                                                           "OBSERVATION_AGE",
                                                           "RECEIVE_AGE",
                                                           "POSITION_STATE",
                                                           "IDENTITY_CONFLICT",
                                                           "WEAPON_AUTHORITY"};
};
struct DonorRecord {
    enum Field : unsigned {
        SEQUENCE,
        TIME,
        VALID,
        SOURCE,
        EPOCH,
        OBS_TIME,
        RECEIVE_TIME,
        OBSERVATION_KNOWN,
        N,
        U,
        E,
        VN,
        VU,
        VE,
        REPORTER,
        LINK,
        count
    };
    static constexpr std::array<const char *, count> names{
        "SEQUENCE", "TIME", "VALID", "SOURCE", "EPOCH", "OBS_TIME", "RECEIVE_TIME", "OBSERVATION_KNOWN",
        "N",        "U",    "E",     "VN",     "VU",    "VE",       "REPORTER",     "LINK"};
};
struct NativeStatus {
    enum Field : unsigned { READY, SCHEMA, INPUT_SEQUENCE, GENERATION, TIME, UPDATE_US, PEAK_US, FAILURE, count };
    static constexpr std::array<const char *, count> names{"READY", "SCHEMA",    "INPUT_SEQUENCE", "GENERATION",
                                                           "TIME",  "UPDATE_US", "PEAK_US",        "FAILURE"};
};
struct DefenseOutput {
    enum Field : unsigned {
        PROXIMITY_VALID,
        PROXIMITY,
        X,
        Y,
        COUNT,
        INDEX,
        DETAIL,
        SOURCE,
        LABEL,
        AZ_DEG,
        EL_DEG,
        AGE,
        DIRECTION_SOURCE,
        RF_AGE,
        OPTICAL_AGE,
        RANGE_AGE,
        RANGE_ESTIMATED,
        RF,
        OPTICAL,
        SIGNAL,
        AFFILIATION,
        IDENTITY_CONFLICT,
        FRIENDLY_PROTECTED,
        RANGE_VALID,
        RANGE_NM,
        GEO_VALID,
        GEO_RANGE_NM,
        GEO_RADIUS_NM,
        GEO_AGE,
        GEO_STATUS,
        COAST,
        VALID,
        count
    };
    static constexpr std::array<const char *, count> names{"PROXIMITY_VALID",
                                                           "PROXIMITY",
                                                           "X",
                                                           "Y",
                                                           "COUNT",
                                                           "INDEX",
                                                           "DETAIL",
                                                           "SOURCE",
                                                           "LABEL",
                                                           "AZ_DEG",
                                                           "EL_DEG",
                                                           "AGE",
                                                           "DIRECTION_SOURCE",
                                                           "RF_AGE",
                                                           "OPTICAL_AGE",
                                                           "RANGE_AGE",
                                                           "RANGE_ESTIMATED",
                                                           "RF",
                                                           "OPTICAL",
                                                           "SIGNAL",
                                                           "AFFILIATION",
                                                           "IDENTITY_CONFLICT",
                                                           "FRIENDLY_PROTECTED",
                                                           "RANGE_VALID",
                                                           "RANGE_NM",
                                                           "GEO_VALID",
                                                           "GEO_RANGE_NM",
                                                           "GEO_RADIUS_NM",
                                                           "GEO_AGE",
                                                           "GEO_STATUS",
                                                           "COAST",
                                                           "VALID"};
};
struct IdentityOutput {
    enum Field : unsigned {
        VALID,
        KIND,
        FRIENDLY,
        HOSTILE,
        AGE,
        AGE_KNOWN,
        FRIEND_AGE,
        FRIEND_AGE_KNOWN,
        HOSTILE_AGE,
        HOSTILE_AGE_KNOWN,
        RECEIVE_AGE,
        RECEIVE_AGE_KNOWN,
        count
    };
    static constexpr std::array<const char *, count> names{"VALID",       "KIND",
                                                           "FRIENDLY",    "HOSTILE",
                                                           "AGE",         "AGE_KNOWN",
                                                           "FRIEND_AGE",  "FRIEND_AGE_KNOWN",
                                                           "HOSTILE_AGE", "HOSTILE_AGE_KNOWN",
                                                           "RECEIVE_AGE", "RECEIVE_AGE_KNOWN"};
};
struct OverviewOutput {
    enum Field : unsigned {
        X,
        Y,
        ROT,
        SOURCE,
        LABEL_CODE,
        KIND,
        AFFILIATION,
        IDENTITY_CONFLICT,
        DATALINK_OBSERVATION_KNOWN,
        DATALINK_RECEIVE_AGE,
        SELECTED,
        RANGED,
        PROXIMITY,
        DATALINK,
        GEO,
        OFFSCALE,
        VECTOR_LEN,
        VECTOR_ROT,
        VECTOR_VALID,
        OPTICAL,
        RF,
        RADAR,
        IRST,
        SOURCES,
        SIGNAL,
        MWS_CURRENT,
        PULSE,
        RF_CURRENT,
        COAST,
        ALPHA,
        ALERT,
        VALID,
        count
    };
    static constexpr std::array<const char *, count> names{"X",
                                                           "Y",
                                                           "ROT",
                                                           "SOURCE",
                                                           "LABEL_CODE",
                                                           "KIND",
                                                           "AFFILIATION",
                                                           "IDENTITY_CONFLICT",
                                                           "DATALINK_OBSERVATION_KNOWN",
                                                           "DATALINK_RECEIVE_AGE",
                                                           "SELECTED",
                                                           "RANGED",
                                                           "PROXIMITY",
                                                           "DATALINK",
                                                           "GEO",
                                                           "OFFSCALE",
                                                           "VECTOR_LEN",
                                                           "VECTOR_ROT",
                                                           "VECTOR_VALID",
                                                           "OPTICAL",
                                                           "RF",
                                                           "RADAR",
                                                           "IRST",
                                                           "SOURCES",
                                                           "SIGNAL",
                                                           "MWS_CURRENT",
                                                           "PULSE",
                                                           "RF_CURRENT",
                                                           "COAST",
                                                           "ALPHA",
                                                           "ALERT",
                                                           "VALID"};
};
struct OverviewHeader {
    enum Field : unsigned {
        RANGE_NM,
        RANGE_VALID,
        PROXIMITY_COUNT,
        POSITION_COUNT,
        Overflow,
        COUNT,
        TIME,
        VALID,
        count
    };
    static constexpr std::array<const char *, count> names{
        "RANGE_NM", "RANGE_VALID", "PROXIMITY_COUNT", "POSITION_COUNT", "OVERFLOW", "COUNT", "TIME", "VALID"};
};
} // namespace Tactical

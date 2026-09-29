<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Third Party Services
    |--------------------------------------------------------------------------
    |
    | This file is for storing the credentials for third party services such
    | as Mailgun, Postmark, AWS and more. This file provides the de facto
    | location for this type of information, allowing packages to have
    | a conventional file to locate the various service credentials.
    |
    */

    'postmark' => [
        'key' => env('POSTMARK_API_KEY'),
    ],

    'resend' => [
        'key' => env('RESEND_API_KEY'),
    ],

    'ses' => [
        'key' => env('AWS_ACCESS_KEY_ID'),
        'secret' => env('AWS_SECRET_ACCESS_KEY'),
        'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
    ],

    'slack' => [
        'notifications' => [
            'bot_user_oauth_token' => env('SLACK_BOT_USER_OAUTH_TOKEN'),
            'channel' => env('SLACK_BOT_USER_DEFAULT_CHANNEL'),
        ],
    ],

    'store_verification' => [
        // Optional App Store Connect "shared secret" (Users and Access > Integrations
        // > In-App Purchase key section has the app-specific shared secret). Not
        // required for non-consumables, but harmless to set if you have one.
        'apple_shared_secret' => env('APPLE_SHARED_SECRET'),

        // Must match the applicationId in mobile/android/app/build.gradle exactly.
        'android_package_name' => env('ANDROID_PACKAGE_NAME', 'com.challenge_education.app'),

        // Absolute path to a Google Cloud service account JSON key with the
        // "View financial data" Play Console permission for this app. Do NOT
        // point this at credentials.json in the repo (see AUTOMATE_GOOGLE_PLAY.md) —
        // that key is a different purpose and must be rotated separately. Create
        // a fresh key for this, keep it outside the repo, and set the path here.
        'google_service_account_path' => env('GOOGLE_PLAY_SERVICE_ACCOUNT_PATH'),
    ],

];

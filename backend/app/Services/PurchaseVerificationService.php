<?php

namespace App\Services;

use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

class PurchaseVerificationService
{
    public function verify(array $payload): array
    {
        $store = $payload['store'] ?? null;
        $transactionId = $payload['transaction_id'] ?? null;
        $purchaseToken = $payload['purchase_token'] ?? null;
        $signedTransaction = $payload['signed_transaction'] ?? null;

        $hasProof = filled($transactionId) || filled($purchaseToken) || filled($signedTransaction);

        if (! in_array($store, ['android', 'ios'], true) || ! $hasProof) {
            return ['verified' => false, 'status' => 'rejected'];
        }

        // Local/testing only: lets automated tests and manual QA simulate a
        // purchase without hitting Apple/Google. Guarded by environment AND
        // a "test_" transaction-id prefix, so it can never fire in production.
        if (app()->environment(['local', 'testing']) && str_starts_with((string) $transactionId, 'test_')) {
            return ['verified' => true, 'status' => 'verified'];
        }

        return $store === 'ios'
            ? $this->verifyIos($payload)
            : $this->verifyAndroid($payload);
    }

    private function verifyIos(array $payload): array
    {
        // NOTE (see B7 in the engineering audit): at the current in_app_purchase /
        // in_app_purchase_storekit plugin version, iOS purchases surface a
        // StoreKit 1 base64 app receipt in verificationData.serverVerificationData,
        // which the client sends here as "signed_transaction". If the plugin is
        // later upgraded to a StoreKit 2 code path, this will instead be a JWS
        // signed transaction and must be verified via the App Store Server API
        // (GET /inApps/v1/transactions/{id}) instead of /verifyReceipt.
        $receiptData = $payload['signed_transaction'] ?? null;
        $productId = $payload['product_id'] ?? null;

        if (! $receiptData) {
            return ['verified' => false, 'status' => 'rejected'];
        }

        $result = $this->callAppleVerifyReceipt(
            $receiptData,
            config('services.store_verification.apple_shared_secret')
        );

        if ($result === null) {
            // Network error or Apple-side failure: don't punish the user for our
            // connectivity problem. Leave it "pending" so the client can retry
            // and a support agent can re-verify manually if it keeps failing.
            return ['verified' => false, 'status' => 'pending'];
        }

        [$status, $receipt] = $result;

        if ($status !== 0) {
            Log::warning('Apple receipt verification rejected.', ['status' => $status, 'product_id' => $productId]);

            return ['verified' => false, 'status' => 'rejected'];
        }

        $purchases = array_merge(
            $receipt['in_app'] ?? [],
            $receipt['latest_receipt_info'] ?? []
        );

        $matched = collect($purchases)->first(
            fn ($item) => ($item['product_id'] ?? null) === $productId
        );

        if (! $matched) {
            Log::warning('Apple receipt verified but did not contain the expected product.', [
                'product_id' => $productId,
            ]);

            return ['verified' => false, 'status' => 'rejected'];
        }

        return ['verified' => true, 'status' => 'verified'];
    }

    /**
     * @return array{0: int, 1: array}|null [status, receipt] on a successful call to Apple, null on transport failure.
     */
    private function callAppleVerifyReceipt(string $receiptData, ?string $sharedSecret): ?array
    {
        $body = array_filter([
            'receipt-data' => $receiptData,
            'password' => $sharedSecret,
            'exclude-old-transactions' => true,
        ], fn ($value) => $value !== null);

        $response = Http::timeout(15)->post('https://buy.itunes.apple.com/verifyReceipt', $body);

        if ($response->failed()) {
            Log::error('Apple verifyReceipt request failed.', ['http_status' => $response->status()]);

            return null;
        }

        $data = $response->json();

        // 21007: this receipt is from the sandbox but was sent to the production
        // endpoint (e.g. Apple review / TestFlight). Retry against sandbox.
        if (($data['status'] ?? null) === 21007) {
            $response = Http::timeout(15)->post('https://sandbox.itunes.apple.com/verifyReceipt', $body);

            if ($response->failed()) {
                Log::error('Apple sandbox verifyReceipt request failed.', ['http_status' => $response->status()]);

                return null;
            }

            $data = $response->json();
        }

        return [(int) ($data['status'] ?? -1), $data['receipt'] ?? []];
    }

    private function verifyAndroid(array $payload): array
    {
        $productId = $payload['product_id'] ?? null;
        $purchaseToken = $payload['purchase_token'] ?? null;
        $packageName = config('services.store_verification.android_package_name');

        if (! $productId || ! $purchaseToken || ! $packageName) {
            return ['verified' => false, 'status' => 'rejected'];
        }

        $accessToken = $this->googleAccessToken();

        if (! $accessToken) {
            // Credentials missing or Google unreachable: don't punish the user,
            // leave it pending for retry / manual re-verification.
            return ['verified' => false, 'status' => 'pending'];
        }

        $url = sprintf(
            'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/%s/purchases/products/%s/tokens/%s',
            $packageName,
            $productId,
            $purchaseToken
        );

        $response = Http::withToken($accessToken)->timeout(15)->get($url);

        if ($response->failed()) {
            Log::warning('Google Play purchase verification request failed.', [
                'http_status' => $response->status(),
                'product_id' => $productId,
            ]);

            return ['verified' => false, 'status' => 'pending'];
        }

        $data = $response->json();

        // purchaseState: 0 = purchased, 1 = canceled, 2 = pending.
        if ((int) ($data['purchaseState'] ?? -1) !== 0) {
            return ['verified' => false, 'status' => 'rejected'];
        }

        return ['verified' => true, 'status' => 'verified'];
    }

    private function googleAccessToken(): ?string
    {
        $credentialsPath = config('services.store_verification.google_service_account_path');

        if (! $credentialsPath || ! is_readable($credentialsPath)) {
            Log::error('Google Play service account credentials are not configured; cannot verify Android purchases.');

            return null;
        }

        $credentials = json_decode((string) file_get_contents($credentialsPath), true);

        if (! is_array($credentials) || empty($credentials['private_key']) || empty($credentials['client_email'])) {
            Log::error('Google Play service account credentials file is malformed.');

            return null;
        }

        $now = time();
        $header = $this->base64UrlEncode(json_encode(['alg' => 'RS256', 'typ' => 'JWT']));
        $claims = $this->base64UrlEncode(json_encode([
            'iss' => $credentials['client_email'],
            'scope' => 'https://www.googleapis.com/auth/androidpublisher',
            'aud' => 'https://oauth2.googleapis.com/token',
            'iat' => $now,
            'exp' => $now + 3600,
        ]));

        $signingInput = "{$header}.{$claims}";
        $signature = '';
        $signed = openssl_sign($signingInput, $signature, $credentials['private_key'], OPENSSL_ALGO_SHA256);

        if (! $signed) {
            Log::error('Failed to sign the Google service account JWT.');

            return null;
        }

        $jwt = $signingInput.'.'.$this->base64UrlEncode($signature);

        $response = Http::asForm()->timeout(15)->post('https://oauth2.googleapis.com/token', [
            'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer',
            'assertion' => $jwt,
        ]);

        if ($response->failed()) {
            Log::error('Failed to obtain a Google OAuth access token.', ['http_status' => $response->status()]);

            return null;
        }

        return $response->json('access_token');
    }

    private function base64UrlEncode(string $data): string
    {
        return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
    }
}

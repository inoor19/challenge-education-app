<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Resources\QuestionPackageResource;
use App\Http\Resources\StorePurchaseResource;
use App\Models\QuestionPackage;
use App\Models\StorePurchase;
use App\Models\TeacherPackage;
use App\Services\EntitlementService;
use App\Services\PurchaseVerificationService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;
use Symfony\Component\HttpKernel\Exception\HttpExceptionInterface;
use Throwable;

class PurchaseController extends Controller
{
    public function __construct(
        private readonly PurchaseVerificationService $verifier,
        private readonly EntitlementService $entitlements,
    ) {}

    public function verify(Request $request): JsonResponse
    {
        $data = $this->validatePurchasePayload($request);

        $purchase = $this->verifyAndPersist($data, $request->user());

        $package = $purchase->questionPackage;

        return response()->json([
            'purchase' => new StorePurchaseResource($purchase),
            'package' => new QuestionPackageResource($package->fresh()
                ->load(['grade', 'subject', 'chapter', 'lesson', 'chapters.subjectPart', 'lessons.chapter'])
                ->loadCount('questions')),
            'owned_packages' => QuestionPackageResource::collection($this->entitlements->ownedPackages($request->user())),
        ]);
    }

    public function restore(Request $request): JsonResponse
    {
        $request->validate([
            'purchases' => ['nullable', 'array'],
            'purchases.*.question_package_id' => ['required_with:purchases', 'exists:question_packages,id'],
            'purchases.*.store' => ['required_with:purchases', Rule::in(['android', 'ios'])],
            'purchases.*.product_id' => ['required_with:purchases', 'string'],
            'purchases.*.transaction_id' => ['nullable', 'string'],
            'purchases.*.purchase_token' => ['nullable', 'string'],
            'purchases.*.signed_transaction' => ['nullable', 'string'],
        ]);

        $results = [];

        // Each entry is verified independently: one stale or mismatched receipt
        // must not abort the whole restore and cost the user every other
        // purchase they were entitled to recover (see B9 in the audit).
        foreach ($request->input('purchases', []) as $index => $purchasePayload) {
            try {
                $data = $this->normalizePurchasePayload($purchasePayload);
                $purchase = $this->verifyAndPersist($data, $request->user());

                $results[] = [
                    'index' => $index,
                    'ok' => true,
                    'status' => $purchase->status,
                    'question_package_id' => $purchase->question_package_id,
                ];
            } catch (Throwable $e) {
                $message = $e instanceof ValidationException
                    ? $e->getMessage()
                    : ($e instanceof HttpExceptionInterface ? $e->getMessage() : 'تعذر التحقق من هذا العنصر.');

                Log::warning('Restore entry failed verification.', [
                    'index' => $index,
                    'payload' => $purchasePayload,
                    'error' => $e->getMessage(),
                ]);

                $results[] = [
                    'index' => $index,
                    'ok' => false,
                    'error' => $message,
                ];
            }
        }

        return response()->json([
            'results' => $results,
            'owned_packages' => QuestionPackageResource::collection($this->entitlements->ownedPackages($request->user())),
        ]);
    }

    /**
     * Shared by verify() and each entry of restore(): validates the product
     * matches the package, calls the store to verify the receipt, and persists
     * the purchase + entitlement atomically.
     */
    private function verifyAndPersist(array $data, $user): StorePurchase
    {
        $package = QuestionPackage::active()->findOrFail($data['question_package_id']);

        abort_unless(
            $package->productIdForStore($data['store']) === $data['product_id'],
            422,
            'معرّف المنتج لا يطابق الحزمة.'
        );

        return DB::transaction(function () use ($data, $package, $user) {
            $verification = $this->verifier->verify($data);
            $transactionId = $data['transaction_id']
                ?? sha1((string) ($data['purchase_token'] ?? $data['signed_transaction']));

            $purchase = StorePurchase::updateOrCreate(
                [
                    'store' => $data['store'],
                    'transaction_id' => $transactionId,
                ],
                [
                    'user_id' => $user->id,
                    'question_package_id' => $package->id,
                    'product_id' => $data['product_id'],
                    'purchase_token' => $data['purchase_token'] ?? null,
                    'signed_transaction' => $data['signed_transaction'] ?? null,
                    'status' => $verification['status'],
                    'verified_at' => $verification['verified'] ? now() : null,
                    'expires_at' => null,
                    'raw_payload' => $data['raw_payload'] ?? $data,
                ]
            );

            if ($purchase->isVerified()) {
                TeacherPackage::updateOrCreate(
                    ['user_id' => $user->id, 'question_package_id' => $package->id],
                    ['purchased_at' => now()]
                );
            }

            return $purchase;
        });
    }

    private function validatePurchasePayload(Request $request): array
    {
        return $request->validate([
            'question_package_id' => ['required', 'exists:question_packages,id'],
            'store' => ['required', Rule::in(['android', 'ios'])],
            'product_id' => ['required', 'string', 'max:255'],
            'transaction_id' => ['nullable', 'string'],
            'purchase_token' => ['nullable', 'string'],
            'signed_transaction' => ['nullable', 'string'],
            'raw_payload' => ['nullable', 'array'],
        ]);
    }

    /**
     * Same validation as validatePurchasePayload(), applied to one array entry
     * from the "purchases" list in restore() rather than the request body.
     */
    private function normalizePurchasePayload(array $payload): array
    {
        return validator($payload, [
            'question_package_id' => ['required', 'exists:question_packages,id'],
            'store' => ['required', Rule::in(['android', 'ios'])],
            'product_id' => ['required', 'string', 'max:255'],
            'transaction_id' => ['nullable', 'string'],
            'purchase_token' => ['nullable', 'string'],
            'signed_transaction' => ['nullable', 'string'],
            'raw_payload' => ['nullable', 'array'],
        ])->validate();
    }
}

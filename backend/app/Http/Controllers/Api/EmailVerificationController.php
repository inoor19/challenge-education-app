<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Resources\UserResource;
use App\Services\EmailVerificationService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class EmailVerificationController extends Controller
{
    public function __construct(private readonly EmailVerificationService $verification)
    {
    }

    public function send(Request $request): JsonResponse
    {
        $user = $request->user();

        if ($user->email_verified_at !== null) {
            return response()->json(['message' => 'بريدك الإلكتروني مؤكد بالفعل.']);
        }

        $this->verification->send($user);

        return response()->json(['message' => 'أرسلنا رمز التحقق إلى بريدك الإلكتروني.']);
    }

    public function verify(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'code' => ['required', 'digits:6'],
        ]);

        $user = $request->user();

        if ($user->email_verified_at === null) {
            $this->verification->verify($user, $validated['code']);
        }

        return response()->json(new UserResource($user->fresh()));
    }
}

<?php

namespace App\Services;

use App\Models\User;
use App\Support\CodeEmail;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Mail;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Validation\ValidationException;

/**
 * 6-digit email codes that prove a new account owns its email address.
 * Same limits as the password-reset code.
 */
class EmailVerificationService
{
    public const CODE_TTL_MINUTES = 15;

    private const RESEND_COOLDOWN_SECONDS = 60;

    private const MAX_WRONG_ATTEMPTS = 5;

    public function send(User $user): void
    {
        $cooldownKey = 'email-verify-send:'.$user->id;

        if (RateLimiter::tooManyAttempts($cooldownKey, 1)) {
            $seconds = RateLimiter::availableIn($cooldownKey);

            throw ValidationException::withMessages([
                'code' => ["يرجى الانتظار {$seconds} ثانية قبل طلب رمز جديد."],
            ]);
        }

        RateLimiter::hit($cooldownKey, self::RESEND_COOLDOWN_SECONDS);

        $code = (string) random_int(100000, 999999);

        DB::table('email_verification_codes')->updateOrInsert(
            ['user_id' => $user->id],
            ['token' => Hash::make($code), 'created_at' => now()]
        );

        RateLimiter::clear($this->attemptsKey($user));

        try {
            Mail::html(
                CodeEmail::html($user->name, $code, 'شكراً لتسجيلك. استخدم هذا الرمز في التطبيق لتأكيد بريدك الإلكتروني:', self::CODE_TTL_MINUTES),
                function ($message) use ($user) {
                    $message->to($user->email)->subject('رمز تأكيد البريد الإلكتروني - ساحة التنافس');
                }
            );
        } catch (\Throwable $e) {
            Log::error('Email verification code failed to send.', ['error' => $e->getMessage()]);
        }
    }

    public function verify(User $user, string $code): void
    {
        $attemptsKey = $this->attemptsKey($user);

        if (RateLimiter::tooManyAttempts($attemptsKey, self::MAX_WRONG_ATTEMPTS)) {
            throw ValidationException::withMessages([
                'code' => ['تجاوزت عدد المحاولات المسموح. اطلب رمزاً جديداً.'],
            ]);
        }

        $row = DB::table('email_verification_codes')->where('user_id', $user->id)->first();

        $expired = ! $row
            || ! $row->created_at
            || Carbon::parse($row->created_at)->addMinutes(self::CODE_TTL_MINUTES)->isPast();

        if ($expired || ! Hash::check($code, $row->token)) {
            RateLimiter::hit($attemptsKey, self::CODE_TTL_MINUTES * 60);

            throw ValidationException::withMessages([
                'code' => ['الرمز غير صحيح أو منتهي الصلاحية.'],
            ]);
        }

        $user->forceFill(['email_verified_at' => now()])->save();
        DB::table('email_verification_codes')->where('user_id', $user->id)->delete();
        RateLimiter::clear($attemptsKey);
    }

    private function attemptsKey(User $user): string
    {
        return 'email-verify-check:'.$user->id;
    }
}

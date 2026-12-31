package io.github.albatros46.loans.web;

import io.github.albatros46.loans.domain.Loan;
import java.time.Instant;

public record LoanResponse(Long id, Long bookId, String memberEmail, Instant lentAt, Instant returnedAt) {
    public static LoanResponse from(Loan loan) { return new LoanResponse(loan.getId(), loan.getBook().getId(), loan.getMemberEmail(), loan.getLentAt(), loan.getReturnedAt()); }
}

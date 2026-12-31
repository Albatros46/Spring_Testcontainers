package io.github.albatros46.loans.error;

public class LoanAlreadyReturnedException extends RuntimeException {
    public LoanAlreadyReturnedException(Long loanId) {
        super("Loan " + loanId + " has already been returned.");
    }
}

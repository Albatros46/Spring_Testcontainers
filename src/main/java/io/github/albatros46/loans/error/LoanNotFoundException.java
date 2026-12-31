package io.github.albatros46.loans.error;

public class LoanNotFoundException extends RuntimeException {
    public LoanNotFoundException(Long id) {
        super("Loan " + id + " not found");
    }
}

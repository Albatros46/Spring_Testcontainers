package io.github.albatros46.frontdesk;

public class LoanServiceException extends RuntimeException {
    public LoanServiceException(String message) {
        super(message);
    }

    public LoanServiceException(String message, Throwable cause) {
        super(message, cause);
    }
}


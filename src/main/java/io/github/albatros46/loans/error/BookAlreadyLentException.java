package io.github.albatros46.loans.error;

public class BookAlreadyLentException extends RuntimeException {
    public BookAlreadyLentException(Long bookId) {
        super("Book " + bookId + " is already lent out");
    }
}

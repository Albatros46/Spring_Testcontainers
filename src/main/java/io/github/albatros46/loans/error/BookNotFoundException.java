package io.github.albatros46.loans.error;

public class BookNotFoundException extends RuntimeException {
    public BookNotFoundException(Long id) {
        super("Book " + id + " not found");
    }
}

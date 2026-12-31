package io.github.albatros46.loans.web;

import io.github.albatros46.loans.domain.Book;

public record BookResponse(Long id, String isbn, String title, String author) {
    public static BookResponse from(Book book) {
        return new BookResponse(book.getId(), book.getIsbn(), book.getTitle(), book.getAuthor());
    }
}
